import QtQuick 2.0
import Amber.Mpris 1.0

// MPRIS for the lock screen, headsets, car Bluetooth and the keypad media keys.
// Metadata is set from JS with try/catch so an older Amber without a field still works.
MprisPlayer {
    id: mpris

    serviceName: "balladeer"
    identity: "Balladeer"
    canControl: true
    canPlay: player.queue.count > 0
    canPause: player.current !== null
    canGoNext: player.queue.count > 0
    canGoPrevious: player.queue.count > 0
    canSeek: player.current !== null
    playbackStatus: player.playing ? Mpris.Playing : (player.current ? Mpris.Paused : Mpris.Stopped)

    onPlayRequested: player.play()
    onPauseRequested: player.pause()
    onPlayPauseRequested: player.toggle()
    onStopRequested: player.pause()
    onNextRequested: player.next()
    onPreviousRequested: player.previous()
    onSeekRequested: player.seekBy(offset / 1000)
    onSetPositionRequested: player.seek(position / 1000)

    function _set(obj, key, value) {
        try { obj[key] = value } catch (e) { }
    }

    function updateMeta() {
        var t = player.current
        var m = mpris.metaData
        if (!m) return
        var artists = []
        if (t && t.artists) for (var i = 0; i < t.artists.length; i++) artists.push(t.artists[i].name)
        _set(m, "trackId", t ? "/org/isaakrichards/balladeer/" + t.videoId.replace(/[^A-Za-z0-9_]/g, "_") : "")
        _set(m, "title", t ? t.title : "")
        _set(m, "contributingArtist", artists.length ? artists : (t && t.subtitle ? [t.subtitle] : []))
        _set(m, "albumTitle", t && t.album ? t.album.name : "")
        _set(m, "duration", player.duration)
        _set(m, "artUrl", t ? t.thumb : "")
    }

    Connections {
        target: player
        onCurrentChanged: mpris.updateMeta()
        onDurationChanged: mpris.updateMeta()
    }
    Component.onCompleted: updateMeta()
}
