import QtQuick 2.0
import QtMultimedia 5.6

// Queue + playback. Tracks are plain objects from the backend; the queue keeps each one
// as JSON plus a few flat roles for the list views.
Item {
    id: player

    property alias queue: queueModel
    property int index: -1
    property var current: null
    readonly property bool playing: audio.playbackState === Audio.PlayingState
    readonly property bool buffering: loading || audio.status === Audio.Loading
                                      || audio.status === Audio.Buffering || audio.status === Audio.Stalled
    property bool loading: false
    readonly property int position: audio.position
    readonly property int duration: audio.duration > 0 ? audio.duration
                                                       : (current && current.duration ? current.duration * 1000 : 0)
    property bool shuffle: false
    property int repeatMode: 0          // 0 off, 1 queue, 2 one song
    property real gain: 1.0
    property bool liked: false
    property bool offline: false

    // Endless radio (OpenTune's "autoplay"): where to get more songs from.
    property string radioPlaylistId: ""
    property string radioContinuation: ""
    property bool fetchingMore: false

    // Sleep timer: minutes left, or -1 to stop after this song, 0 = off.
    property int sleepMinutes: 0
    property bool stopAfterCurrent: false

    property int _errorStreak: 0
    property int _token: 0

    signal message(string text)

    ListModel { id: queueModel }

    Audio {
        id: audio
        autoLoad: true
        audioRole: Audio.MusicRole
        volume: player.gain
        playbackRate: app.backend.settings.speed ? app.backend.settings.speed : 1.0
        onStatusChanged: {
            if (status === Audio.EndOfMedia) player._ended()
            else if (status === Audio.Buffered || status === Audio.Loaded) player._errorStreak = 0
        }
        onError: {
            if (error === Audio.NoError) return
            player.message(errorString || qsTr("Playback error"))
            player._skipAfterError()
        }
    }

    Timer {
        id: sleepTimer
        interval: 60000
        repeat: true
        running: player.sleepMinutes > 0
        onTriggered: {
            player.sleepMinutes--
            if (player.sleepMinutes <= 0) {
                player.pause()
                player.message(qsTr("Sleep timer: paused"))
            }
        }
    }

    // ------------------------------------------------------------------ queue
    function _entry(t) {
        return {
            videoId: t.videoId, title: t.title || "", subtitle: t.subtitle || "",
            thumb: t.thumb || "", duration: t.duration || 0, json: JSON.stringify(t)
        }
    }

    function trackAt(i) {
        if (i < 0 || i >= queueModel.count) return null
        return JSON.parse(queueModel.get(i).json)
    }

    function _shuffled(list) {
        var a = list.slice(0)
        for (var i = a.length - 1; i > 0; i--) {
            var j = Math.floor(Math.random() * (i + 1))
            var tmp = a[i]; a[i] = a[j]; a[j] = tmp
        }
        return a
    }

    function _playable(list) {
        var out = []
        for (var i = 0; i < list.length; i++) if (list[i] && list[i].videoId) out.push(list[i])
        return out
    }

    // Replace the queue. start = -1 means a random first song.
    function playList(tracks, start, opts) {
        opts = opts || {}
        var list = _playable(tracks)
        if (!list.length) return
        var first = start >= 0 && start < tracks.length ? tracks[start] : null
        if (opts.shuffle || start < 0) {
            list = _shuffled(list)
            shuffle = true
        } else {
            shuffle = false
        }
        queueModel.clear()
        var startAt = 0
        for (var i = 0; i < list.length; i++) {
            queueModel.append(_entry(list[i]))
            if (first && list[i].videoId === first.videoId && startAt === 0) startAt = i
        }
        radioPlaylistId = opts.radioId || ""
        radioContinuation = ""
        playAt(startAt)
    }

    // One song: play it and let the radio fill the queue, like OpenTune does.
    function playOne(track) {
        queueModel.clear()
        queueModel.append(_entry(track))
        shuffle = false
        radioPlaylistId = "RDAMVM" + track.videoId
        radioContinuation = ""
        playAt(0)
        _fetchMore(true)
    }

    // Radio from a song or a mix playlist id (artist radio, album shuffle...).
    function playRadio(videoId, playlistId) {
        loading = true
        app.backend.req(videoId ? "radio" : "up_next", videoId ? [videoId, playlistId || null] : [null, playlistId],
                        function (r) {
            loading = false
            if (!r.items.length) { message(qsTr("Nothing to play")); return }
            queueModel.clear()
            for (var i = 0; i < r.items.length; i++) queueModel.append(_entry(r.items[i]))
            radioPlaylistId = r.playlistId || playlistId || ""
            radioContinuation = r.continuation || ""
            shuffle = false
            playAt(0)
        }, function (err) { loading = false; message(err) })
    }

    function enqueue(track) { enqueueList([track]) }

    function enqueueList(tracks) {
        var list = _playable(tracks)
        for (var i = 0; i < list.length; i++) queueModel.append(_entry(list[i]))
        if (index < 0 && queueModel.count) playAt(0)
    }

    function playNext(track) { playNextList([track]) }

    function playNextList(tracks) {
        var list = _playable(tracks)
        if (index < 0) { enqueueList(list); return }
        for (var i = 0; i < list.length; i++) queueModel.insert(index + 1 + i, _entry(list[i]))
    }

    function removeAt(i) {
        if (i < 0 || i >= queueModel.count) return
        if (i === index) {
            queueModel.remove(i)
            if (queueModel.count === 0) { stop(); return }
            playAt(Math.min(i, queueModel.count - 1))
            return
        }
        queueModel.remove(i)
        if (i < index) index--
    }

    function moveItem(from, to) {
        if (to < 0 || to >= queueModel.count || from === to) return
        queueModel.move(from, to, 1)
        if (from === index) index = to
        else if (from < index && to >= index) index--
        else if (from > index && to <= index) index++
    }

    function clearUpcoming() {
        while (queueModel.count > index + 1) queueModel.remove(queueModel.count - 1)
    }

    function shuffleUpcoming() {
        var rest = []
        for (var i = index + 1; i < queueModel.count; i++) rest.push(queueModel.get(i).json)
        rest = _shuffled(rest)
        clearUpcoming()
        for (var j = 0; j < rest.length; j++) queueModel.append(_entry(JSON.parse(rest[j])))
    }

    function setShuffle(on) {
        shuffle = on
        if (on) shuffleUpcoming()
    }

    function cycleRepeat() { repeatMode = (repeatMode + 1) % 3 }

    function queueTracks() {
        var out = []
        for (var i = 0; i < queueModel.count; i++) out.push(JSON.parse(queueModel.get(i).json))
        return out
    }

    // --------------------------------------------------------------- playback
    function playAt(i) {
        var t = trackAt(i)
        if (!t) return
        index = i
        current = t
        liked = false
        loading = true
        audio.stop()
        var token = ++_token
        app.backend.req("prepare", [t], function (r) {
            if (token !== _token) return
            gain = r.gain
            liked = r.liked
            offline = r.offline
            if (audio.source == r.url) audio.seek(0)
            audio.source = r.url
            audio.play()
            loading = false
            _fetchMore(false)
        }, function (err) {
            if (token !== _token) return
            loading = false
            message(err)
            _skipAfterError()
        })
    }

    function _skipAfterError() {
        _errorStreak++
        if (_errorStreak >= 3) {
            _errorStreak = 0
            audio.stop()
            message(qsTr("Stopped after repeated errors"))
            return
        }
        skipTimer.restart()
    }

    Timer { id: skipTimer; interval: 1200; onTriggered: player.next() }

    function _ended() {
        if (stopAfterCurrent) {
            stopAfterCurrent = false
            sleepMinutes = 0
            audio.stop()
            message(qsTr("Sleep timer: stopped"))
            return
        }
        if (repeatMode === 2) { audio.seek(0); audio.play(); return }
        next()
    }

    function next() {
        if (index + 1 < queueModel.count) { playAt(index + 1); return }
        if (repeatMode === 1 && queueModel.count) { playAt(0); return }
        if (app.backend.settings.autoRadio && current) {
            _fetchMore(true, function () {
                if (index + 1 < queueModel.count) playAt(index + 1)
            })
            return
        }
        audio.stop()
    }

    function previous() {
        if (audio.position > 3000 || index <= 0) { audio.seek(0); if (!playing) audio.play(); return }
        playAt(index - 1)
    }

    function play() {
        if (!current && queueModel.count) { playAt(Math.max(index, 0)); return }
        audio.play()
    }
    function pause() { audio.pause() }
    function toggle() { if (playing) pause(); else play() }
    function stop() {
        audio.stop()
        _token++
        current = null
        index = -1
    }
    function seek(ms) { audio.seek(Math.max(0, Math.min(ms, duration))) }
    function seekBy(ms) { seek(audio.position + ms) }

    function toggleLike() {
        if (!current) return
        var on = !liked
        liked = on
        app.backend.req("like", [current, on])
    }

    // ------------------------------------------------------------ endless radio
    function _fetchMore(force, done) {
        if (fetchingMore) return
        if (!force && (!app.backend.settings.autoRadio || index < queueModel.count - 2)) return
        if (!current) return
        var args
        if (radioContinuation) args = ["up_next", [null, radioPlaylistId, null, radioContinuation]]
        else if (radioPlaylistId) args = ["up_next", [current.videoId, radioPlaylistId]]
        else args = ["radio", [current.videoId]]
        fetchingMore = true
        app.backend.req(args[0], args[1], function (r) {
            fetchingMore = false
            var have = {}
            for (var i = 0; i < queueModel.count; i++) have[queueModel.get(i).videoId] = true
            var added = 0
            for (var j = 0; j < r.items.length; j++) {
                if (have[r.items[j].videoId]) continue
                have[r.items[j].videoId] = true
                queueModel.append(_entry(r.items[j]))
                added++
            }
            if (r.playlistId) radioPlaylistId = r.playlistId
            radioContinuation = r.continuation || ""
            if (!added && !radioContinuation && args[0] !== "radio") {
                // This mix ran dry: reseed from the current song.
                radioPlaylistId = "RDAMVM" + current.videoId
            }
            if (done) done()
        }, function (err) {
            fetchingMore = false
            if (done) message(err)
        })
    }
}
