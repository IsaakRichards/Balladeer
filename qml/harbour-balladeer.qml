import QtQuick 2.0
import Sailfish.Silica 1.0
import "components"
import "pages"
import "dpad8020"

ApplicationWindow {
    id: app

    initialPage: Component { HomePage { } }
    cover: Qt.resolvedUrl("cover/CoverPage.qml")
    allowedOrientations: Orientation.Portrait

    property alias backend: backend
    property alias player: player

    Backend {
        id: backend
        onFailure: app.toast(message)
        onStreamError: if (player.current && player.current.videoId === videoId) app.toast(message)
        onDownloadFinished: app.toast(qsTr("Downloaded"))
        onDownloadFailed: app.toast(qsTr("Download failed: %1").arg(message))
    }

    Player {
        id: player
        onMessage: app.toast(text)
    }

    // Lock screen, headset, car Bluetooth controls. Loaded separately so a phone without
    // Amber.Mpris still runs the app.
    Loader {
        id: mpris
        source: "components/MprisBridge.qml"
        onStatusChanged: if (status === Loader.Error) console.log("MPRIS unavailable")
    }

    // Fallback media hooks for the keypad layer (5 / 4 / 6) if MPRIS failed to load.
    QtObject {
        signal playPauseRequested()
        signal nextRequested()
        signal previousRequested()
        onPlayPauseRequested: player.toggle()
        onNextRequested: player.next()
        onPreviousRequested: player.previous()
    }

    // Space for the mini player under every page.
    Binding {
        target: app
        property: "bottomMargin"
        value: miniPlayer.shown ? miniPlayer.height : 0
    }

    MiniPlayer {
        id: miniPlayer
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        z: 50
    }

    // ------------------------------------------------------------------ toasts
    Rectangle {
        id: toastBox
        z: 60
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: (miniPlayer.shown ? miniPlayer.height : 0) + Theme.paddingLarge
        width: Math.min(parent.width - 2 * Theme.horizontalPageMargin, toastLabel.implicitWidth + 2 * Theme.paddingLarge)
        height: toastLabel.height + 2 * Theme.paddingMedium
        radius: Theme.paddingSmall
        color: Theme.rgba(Theme.highlightDimmerColor, 0.95)
        opacity: 0
        visible: opacity > 0
        Behavior on opacity { FadeAnimation { } }
        Label {
            id: toastLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, app.width - 2 * Theme.horizontalPageMargin - 2 * Theme.paddingLarge)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeSmall
        }
        Timer { id: toastTimer; interval: 3000; onTriggered: toastBox.opacity = 0 }
    }

    function toast(text) {
        if (!text) return
        toastLabel.text = text
        toastBox.opacity = 1
        toastTimer.restart()
    }

    Dpad8020Layer { id: dpad }

    // --------------------------------------------------------------- navigation
    function isPlayable(item) {
        return item && item.videoId && (item.type === "song" || item.type === "video" || item.type === "episode")
    }

    function openItem(item) {
        if (!item) return
        if (isPlayable(item)) { player.playOne(item); return }
        if (item.type === "artist")
            pageStack.push(Qt.resolvedUrl("pages/ArtistPage.qml"), { item: item })
        else
            pageStack.push(Qt.resolvedUrl("pages/CollectionPage.qml"), { item: item })
    }

    function openMore(shelf) {
        var m = shelf.more
        if (m && m.browseId) {
            if (m.browseId.indexOf("VL") === 0 || m.browseId.indexOf("MPREb") === 0)
                pageStack.push(Qt.resolvedUrl("pages/CollectionPage.qml"),
                               { item: { type: m.browseId.indexOf("VL") === 0 ? "playlist" : "album", browseId: m.browseId } })
            else
                pageStack.push(Qt.resolvedUrl("pages/ExplorePage.qml"),
                               { browseId: m.browseId, params: m.params || "", title: shelf.title })
        } else if (m && m.query) {
            pageStack.push(Qt.resolvedUrl("pages/SearchPage.qml"), { presetQuery: m.query })
        } else {
            pageStack.push(Qt.resolvedUrl("pages/TrackListPage.qml"), { title: shelf.title, items: shelf.items })
        }
    }

    function openArtist(track) {
        var a = track && track.artists ? track.artists : []
        for (var i = 0; i < a.length; i++) {
            if (a[i].id) { openItem({ type: "artist", browseId: a[i].id, title: a[i].name }); return }
        }
        if (a.length) pageStack.push(Qt.resolvedUrl("pages/SearchPage.qml"), { presetQuery: a[0].name, presetFilter: "artists" })
        else toast(qsTr("No artist link"))
    }

    function openAlbum(track) {
        if (track && track.album && track.album.id)
            openItem({ type: "album", browseId: track.album.id, title: track.album.name })
        else
            toast(qsTr("No album link"))
    }

    // Play an album/playlist/artist card directly (shuffle / radio optional).
    function playCollection(item, mode) {
        if (item.type === "artist" || mode === "radio") {
            var pid = mode === "shuffle" ? (item.shuffleId || item.radioId) : (item.radioId || item.shuffleId)
            if (!pid && item.playlistId) pid = item.playlistId
            if (pid) { player.playRadio(null, pid); return }
            if (item.type === "artist") {
                backend.req("page", [item], function (page) {
                    var p = mode === "shuffle" ? (page.shuffleId || page.radioId) : (page.radioId || page.shuffleId)
                    if (p) player.playRadio(null, p)
                    else toast(qsTr("Nothing to play"))
                })
                return
            }
        }
        backend.req("page", [item], function (page) {
            if (!page.tracks || !page.tracks.length) { toast(qsTr("Nothing to play")); return }
            player.playList(page.tracks, mode === "shuffle" ? -1 : 0, { shuffle: mode === "shuffle", radioId: page.radioId || "" })
        })
    }

    function enqueueCollection(item, next) {
        backend.req("page", [item], function (page) {
            if (!page.tracks || !page.tracks.length) return
            if (next) player.playNextList(page.tracks)
            else player.enqueueList(page.tracks)
            toast(qsTr("%n songs queued", "", page.tracks.length))
        })
    }

    function addToPlaylist(tracks) {
        pageStack.push(Qt.resolvedUrl("pages/PlaylistPickerDialog.qml"), { tracks: tracks })
    }

    function formatTime(ms) {
        if (!ms || ms < 0) ms = 0
        var s = Math.floor(ms / 1000)
        var h = Math.floor(s / 3600)
        var m = Math.floor((s % 3600) / 60)
        var sec = s % 60
        var mm = (h > 0 && m < 10 ? "0" : "") + m
        return (h > 0 ? h + ":" : "") + mm + ":" + (sec < 10 ? "0" : "") + sec
    }
}
