import QtQuick 2.0
import Sailfish.Silica 1.0

// Docked bar under every page: tap for Now Playing, buttons for play/pause and next.
BackgroundItem {
    id: mini
    readonly property bool shown: player.current !== null
    height: shown ? Theme.itemSizeMedium : 0
    visible: shown
    clip: true
    highlightedColor: Theme.rgba(Theme.highlightBackgroundColor, Theme.highlightBackgroundOpacity)

    onClicked: {
        var top = pageStack.currentPage
        if (top && top.objectName === "nowPlaying") return
        pageStack.push(Qt.resolvedUrl("../pages/NowPlayingPage.qml"))
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.rgba(Theme.overlayBackgroundColor || "black", 0.92)
        z: -1
    }
    Rectangle {
        id: progress
        anchors { left: parent.left; top: parent.top }
        height: Math.max(2, Theme.paddingSmall / 2)
        width: player.duration > 0 ? parent.width * player.position / player.duration : 0
        color: Theme.highlightColor
    }

    Thumb {
        id: art
        x: Theme.paddingMedium
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.itemSizeMedium - 2 * Theme.paddingMedium
        height: width
        source: player.current ? player.current.thumb : ""
    }
    Column {
        anchors {
            left: art.right; leftMargin: Theme.paddingMedium
            right: buttons.left; rightMargin: Theme.paddingSmall
            verticalCenter: parent.verticalCenter
        }
        Label {
            width: parent.width
            text: player.current ? player.current.title : ""
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeSmall
            color: mini.highlighted ? Theme.highlightColor : Theme.primaryColor
        }
        Label {
            width: parent.width
            text: player.buffering ? qsTr("Loading…") : (player.current ? player.current.subtitle : "")
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryColor
        }
    }
    Row {
        id: buttons
        anchors { right: parent.right; rightMargin: Theme.paddingSmall; verticalCenter: parent.verticalCenter }
        IconButton {
            icon.source: player.playing ? "image://theme/icon-m-pause" : "image://theme/icon-m-play"
            onClicked: player.toggle()
            BusyIndicator {
                anchors.centerIn: parent
                size: BusyIndicatorSize.Small
                running: player.buffering
            }
        }
        IconButton {
            icon.source: "image://theme/icon-m-next"
            onClicked: player.next()
        }
    }
}
