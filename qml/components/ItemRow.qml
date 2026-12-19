import QtQuick 2.0
import Sailfish.Silica 1.0

// One row for anything: song, video, album, playlist or artist.
// Tap plays songs / opens the rest; hold (or Select held on the keypad) shows actions.
ListItem {
    id: row

    property var item: ({})
    property var siblings: null      // sibling items
    property bool playAsList: false  // tap queues the whole list (albums, playlists); else song + radio
    property int listIndex: -1
    property bool showThumb: true
    property bool queueMode: false   // rows of the queue page
    property bool removable: false   // own playlists / downloads
    signal removeRequested()

    readonly property bool playable: app.isPlayable(item)
    readonly property bool isCurrent: playable && player.current !== null && player.current.videoId === item.videoId
    readonly property bool isDownloaded: playable && app.backend.downloadsRevision >= 0 && app.backend.downloaded[item.videoId] === true
    readonly property var dlProgress: playable && app.backend.downloadsRevision >= 0 ? app.backend.downloadProgress[item.videoId] : undefined

    contentHeight: Theme.itemSizeMedium
    menu: contextMenu

    onClicked: {
        if (queueMode) { player.playAt(listIndex); return }
        if (playable && playAsList && siblings && siblings.length > 1) {
            player.playList(siblings, listIndex, {})
        } else {
            app.openItem(item)
        }
    }

    Thumb {
        id: thumb
        visible: row.showThumb
        x: Theme.horizontalPageMargin
        anchors.verticalCenter: parent.verticalCenter
        width: visible ? Theme.itemSizeMedium - Theme.paddingMedium * 2 : 0
        height: width
        source: row.item.thumb || ""
        fallbackIcon: row.item.type === "artist" ? "image://theme/icon-m-person"
                     : (row.item.type === "album" || row.item.type === "playlist") ? "image://theme/icon-m-media-albums"
                     : "image://theme/icon-m-music"
        Rectangle {
            anchors.fill: parent
            visible: row.isCurrent
            color: Theme.rgba("black", 0.45)
            Image {
                anchors.centerIn: parent
                source: player.playing ? "image://theme/icon-m-play" : "image://theme/icon-m-pause"
                width: Theme.iconSizeSmallPlus; height: width
                sourceSize.width: width; sourceSize.height: height
            }
        }
    }

    Column {
        anchors {
            left: thumb.right; leftMargin: row.showThumb ? Theme.paddingMedium : Theme.horizontalPageMargin
            right: badge.left; rightMargin: Theme.paddingSmall
            verticalCenter: parent.verticalCenter
        }
        Label {
            width: parent.width
            text: (row.item.index && !row.showThumb ? row.item.index + ". " : "") + (row.item.title || "")
            truncationMode: TruncationMode.Fade
            color: row.isCurrent || row.highlighted ? Theme.highlightColor : Theme.primaryColor
            font.pixelSize: Theme.fontSizeSmall
        }
        Label {
            width: parent.width
            text: {
                var parts = []
                if (row.item.type === "video") parts.push(qsTr("Video"))
                else if (row.item.type === "album") parts.push(row.item.label || qsTr("Album"))
                else if (row.item.type === "playlist") parts.push(qsTr("Playlist"))
                else if (row.item.type === "artist" && !row.item.subtitle) parts.push(qsTr("Artist"))
                if (row.item.subtitle) parts.push(row.item.subtitle)
                return parts.join(" \u2022 ")
            }
            visible: text.length > 0
            truncationMode: TruncationMode.Fade
            color: row.isCurrent || row.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
            font.pixelSize: Theme.fontSizeExtraSmall
        }
    }

    Row {
        id: badge
        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
        spacing: Theme.paddingSmall
        Image {
            visible: row.isDownloaded
            source: "image://theme/icon-s-cloud-download"
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            visible: row.dlProgress !== undefined
            text: Math.round((row.dlProgress || 0) * 100) + "%"
            font.pixelSize: Theme.fontSizeTiny
            color: Theme.highlightColor
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            visible: row.playable && row.item.duration > 0
            text: app.formatTime(row.item.duration * 1000)
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryColor
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Component {
        id: contextMenu
        ContextMenu {
            // ----- songs
            MenuItem {
                visible: row.playable && !row.queueMode
                text: qsTr("Play next")
                onClicked: { player.playNext(row.item); app.toast(qsTr("Plays next")) }
            }
            MenuItem {
                visible: row.playable && !row.queueMode
                text: qsTr("Add to queue")
                onClicked: { player.enqueue(row.item); app.toast(qsTr("Added to queue")) }
            }
            MenuItem {
                visible: row.playable
                text: qsTr("Start radio")
                onClicked: player.playRadio(row.item.videoId, row.item.radioId || null)
            }
            MenuItem {
                visible: row.playable
                text: qsTr("Like")
                onClicked: { app.backend.req("like", [row.item, true]); app.toast(qsTr("Added to Liked songs")) }
            }
            MenuItem {
                visible: row.playable
                text: qsTr("Add to playlist…")
                onClicked: app.addToPlaylist([row.item])
            }
            MenuItem {
                visible: row.playable && !row.isDownloaded && row.dlProgress === undefined
                text: qsTr("Download")
                onClicked: app.backend.download([row.item])
            }
            MenuItem {
                visible: row.playable && row.isDownloaded
                text: qsTr("Delete download")
                onClicked: app.backend.forgetDownload(row.item.videoId)
            }
            MenuItem {
                visible: row.playable && row.item.album !== undefined && row.item.album !== null && !!row.item.album.id
                text: qsTr("Go to album")
                onClicked: app.openAlbum(row.item)
            }
            MenuItem {
                visible: row.playable && row.item.artists !== undefined && row.item.artists.length > 0
                text: qsTr("Go to artist")
                onClicked: app.openArtist(row.item)
            }
            // ----- queue
            MenuItem {
                visible: row.queueMode
                text: qsTr("Move up")
                onClicked: player.moveItem(row.listIndex, row.listIndex - 1)
            }
            MenuItem {
                visible: row.queueMode
                text: qsTr("Move down")
                onClicked: player.moveItem(row.listIndex, row.listIndex + 1)
            }
            MenuItem {
                visible: row.queueMode && row.listIndex !== player.index
                text: qsTr("Play next")
                onClicked: player.moveItem(row.listIndex, row.listIndex < player.index ? player.index : player.index + 1)
            }
            MenuItem {
                visible: row.queueMode
                text: qsTr("Remove from queue")
                onClicked: player.removeAt(row.listIndex)
            }
            // ----- collections
            MenuItem {
                visible: !row.playable
                text: row.item.type === "artist" ? qsTr("Shuffle") : qsTr("Play")
                onClicked: app.playCollection(row.item, row.item.type === "artist" ? "shuffle" : "play")
            }
            MenuItem {
                visible: !row.playable && row.item.type !== "artist"
                text: qsTr("Shuffle")
                onClicked: app.playCollection(row.item, "shuffle")
            }
            MenuItem {
                visible: !row.playable
                text: qsTr("Start radio")
                onClicked: app.playCollection(row.item, "radio")
            }
            MenuItem {
                visible: !row.playable && row.item.type !== "artist"
                text: qsTr("Play next")
                onClicked: app.enqueueCollection(row.item, true)
            }
            MenuItem {
                visible: !row.playable && row.item.type !== "artist"
                text: qsTr("Add to queue")
                onClicked: app.enqueueCollection(row.item, false)
            }
            MenuItem {
                visible: !row.playable && !!(row.item.browseId || row.item.playlistId)
                text: qsTr("Save to library")
                onClicked: { app.backend.req("save_item", [row.item, true]); app.toast(qsTr("Saved")) }
            }
            // ----- removable lists
            MenuItem {
                visible: row.removable
                text: qsTr("Remove")
                onClicked: row.removeRequested()
            }
        }
    }
}
