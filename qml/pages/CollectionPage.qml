import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

// Album or playlist.
Page {
    id: page
    objectName: "collection"

    property var item: ({})
    property var info: null
    property var tracks: []
    property string continuation: ""
    property bool loading: true
    property bool loadingMore: false
    property bool saved: false
    property string error: ""

    function load() {
        loading = true
        app.backend.req("page", [item], function (r) {
            info = r
            tracks = r.tracks
            continuation = r.continuation || ""
            saved = r.saved
            loading = false
        }, function (err) { loading = false; error = err })
    }

    function loadMore(then) {
        if (!continuation || loadingMore) { if (then) then(); return }
        loadingMore = true
        app.backend.req("more", [continuation], function (r) {
            tracks = tracks.concat(r.items)
            continuation = r.continuation || ""
            loadingMore = false
            if (then) then()
        }, function () { loadingMore = false; continuation = ""; if (then) then() })
    }

    // Long playlists arrive in pages; "Play all"/"Download all" fetch the rest first.
    function withAllTracks(fn, rounds) {
        rounds = rounds === undefined ? 20 : rounds
        if (!continuation || rounds <= 0) { fn(tracks); return }
        loadMore(function () { withAllTracks(fn, rounds - 1) })
    }

    function toggleSave() {
        var it = { type: info.kind, browseId: info.browseId, title: info.title,
                   subtitle: info.subtitle || info.author || "", thumb: info.thumb, playlistId: info.playlistId || "" }
        saved = !saved
        app.backend.req("save_item", [it, saved])
        app.toast(saved ? qsTr("Saved to library") : qsTr("Removed from library"))
    }

    Component.onCompleted: load()

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.tracks
        onAtYEndChanged: if (atYEnd && contentHeight > height) page.loadMore()

        PullDownMenu {
            visible: page.info !== null
            MenuItem {
                text: page.saved ? qsTr("Remove from library") : qsTr("Save to library")
                onClicked: page.toggleSave()
            }
            MenuItem {
                text: qsTr("Download all")
                onClicked: page.withAllTracks(function (t) { app.backend.download(t) })
            }
            MenuItem {
                text: qsTr("Add all to playlist…")
                onClicked: page.withAllTracks(function (t) { app.addToPlaylist(t) })
            }
            MenuItem {
                text: qsTr("Add all to queue")
                onClicked: page.withAllTracks(function (t) { player.enqueueList(t); app.toast(qsTr("%n songs queued", "", t.length)) })
            }
            MenuItem {
                visible: !!(page.info && page.info.artists && page.info.artists.length)
                text: qsTr("Go to artist")
                onClicked: app.openArtist(page.info)
            }
        }

        header: Column {
            width: list.width
            PageHeader {
                title: page.info ? page.info.title : (page.item.title || "")
                description: page.info ? (page.info.author || page.info.subtitle || "") : ""
            }
            Item {
                width: parent.width
                height: art.height + Theme.paddingLarge
                visible: page.info !== null
                Thumb {
                    id: art
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width * 0.6, Theme.itemSizeHuge * 2)
                    height: width
                    source: page.info ? page.info.thumb : ""
                    fallbackIcon: "image://theme/icon-m-media-albums"
                }
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                horizontalAlignment: Text.AlignHCenter
                visible: text.length > 0
                text: page.info ? [page.info.subtitle, page.info.secondSubtitle].filter(function (s) { return !!s }).join(" \u2022 ") : ""
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: page.tracks.length > 0
                spacing: Theme.paddingLarge
                IconButton {
                    icon.source: "image://theme/icon-m-play"
                    onClicked: page.withAllTracks(function (t) { player.playList(t, 0, { radioId: page.info.radioId || "" }) })
                }
                IconButton {
                    icon.source: "image://theme/icon-m-shuffle"
                    onClicked: page.withAllTracks(function (t) { player.playList(t, -1, { shuffle: true, radioId: page.info.radioId || "" }) })
                }
                IconButton {
                    icon.source: "image://theme/icon-m-media-radio"
                    visible: !!(page.info && (page.info.radioId || page.info.playlistId))
                    onClicked: player.playRadio(null, page.info.radioId || page.info.playlistId)
                }
                IconButton {
                    icon.source: page.saved ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
                    onClicked: page.toggleSave()
                }
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                visible: !!(page.info && page.info.description)
                text: page.info ? page.info.description : ""
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }
        }

        delegate: ItemRow {
            width: list.width
            item: modelData
            siblings: page.tracks
            playAsList: true
            listIndex: index
            showThumb: page.info === null || page.info.kind !== "album"
        }

        footer: Column {
            width: list.width
            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                running: page.loadingMore
                visible: running
            }
            Repeater {
                model: page.info && !page.continuation ? page.info.related : []
                ShelfBlock { shelf: modelData }
            }
        }

        ViewPlaceholder {
            enabled: !page.loading && page.tracks.length === 0
            text: page.error ? qsTr("Couldn't open this") : qsTr("Nothing here")
            hintText: page.error
        }
        VerticalScrollDecorator { }
    }

    BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: page.loading
    }
}
