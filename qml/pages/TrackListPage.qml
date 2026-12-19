import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

// A plain list of items: a shelf's "Show all", Liked songs, History, Downloads,
// or one of your own playlists (localPlaylistId set).
Page {
    id: page
    objectName: "trackList"

    property string title: ""
    property var items: []
    property string source: ""          // "liked" | "history" | "mostPlayed" | "downloads" | "local" | ""
    property int localPlaylistId: -1
    property bool loading: false

    readonly property var tracks: {
        var out = []
        for (var i = 0; i < items.length; i++) if (app.isPlayable(items[i])) out.push(items[i])
        return out
    }

    function reload() {
        if (!source) return
        loading = true
        var call = { liked: ["liked"], history: ["history", 500], mostPlayed: ["most_played", 100],
                     downloads: ["downloads"], local: ["playlist_tracks", localPlaylistId] }[source]
        app.backend.req("library_call", call, function (r) { items = r; loading = false },
                        function () { loading = false })
    }

    Component.onCompleted: reload()

    SilicaListView {
        id: view
        anchors.fill: parent
        model: page.items

        PullDownMenu {
            visible: page.tracks.length > 0 || page.source === "local" || page.source === "history"
            MenuItem {
                visible: page.source === "local"
                text: qsTr("Delete playlist")
                onClicked: Remorse.popupAction(page, qsTr("Deleted"), function () {
                    app.backend.req("library_call", ["delete_playlist", page.localPlaylistId])
                    pageStack.pop()
                })
            }
            MenuItem {
                visible: page.source === "local"
                text: qsTr("Rename")
                onClicked: {
                    var d = pageStack.push(Qt.resolvedUrl("NameDialog.qml"), { name: page.title })
                    d.accepted.connect(function () {
                        page.title = d.name
                        app.backend.req("library_call", ["rename_playlist", page.localPlaylistId, d.name])
                    })
                }
            }
            MenuItem {
                visible: page.source === "history"
                text: qsTr("Clear history")
                onClicked: Remorse.popupAction(page, qsTr("Cleared"), function () {
                    app.backend.req("library_call", ["clear_history"], function () { page.items = [] })
                })
            }
            MenuItem {
                visible: page.tracks.length > 0 && page.source !== "downloads"
                text: qsTr("Download all")
                onClicked: app.backend.download(page.tracks)
            }
            MenuItem {
                visible: page.tracks.length > 0
                text: qsTr("Add all to queue")
                onClicked: { player.enqueueList(page.tracks); app.toast(qsTr("%n songs queued", "", page.tracks.length)) }
            }
        }

        header: Column {
            width: view.width
            PageHeader { title: page.title }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: page.tracks.length > 1
                spacing: Theme.paddingLarge
                IconButton {
                    icon.source: "image://theme/icon-m-play"
                    onClicked: player.playList(page.tracks, 0, {})
                }
                IconButton {
                    icon.source: "image://theme/icon-m-shuffle"
                    onClicked: player.playList(page.tracks, -1, { shuffle: true })
                }
            }
        }

        delegate: ItemRow {
            width: view.width
            item: modelData
            siblings: page.tracks
            listIndex: {
                for (var i = 0; i < page.tracks.length; i++) if (page.tracks[i] === modelData) return i
                return -1
            }
            playAsList: page.source !== "" || page.tracks.length === page.items.length
            removable: page.source === "local" || page.source === "downloads" || page.source === "liked"
            onRemoveRequested: {
                if (page.source === "local")
                    app.backend.req("library_call", ["remove_from_playlist", page.localPlaylistId, modelData.pos], page.reload)
                else if (page.source === "downloads") {
                    app.backend.forgetDownload(modelData.videoId)
                    page.reload()
                } else if (page.source === "liked")
                    app.backend.req("like", [modelData, false], page.reload)
            }
        }

        ViewPlaceholder {
            enabled: !page.loading && page.items.length === 0
            text: qsTr("Nothing here yet")
        }
        VerticalScrollDecorator { }
    }
}
