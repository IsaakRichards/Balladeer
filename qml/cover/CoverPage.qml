import QtQuick 2.0
import Sailfish.Silica 1.0

CoverBackground {
    readonly property var t: player.current

    Image {
        anchors.fill: parent
        source: t ? (t.thumb || "").replace(/=w\d+-h\d+.*$/, "=w400-h400-l90-rj") : ""
        fillMode: Image.PreserveAspectCrop
        opacity: 0.35
        visible: status === Image.Ready
    }

    Column {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.paddingLarge }
        spacing: Theme.paddingSmall
        Label {
            width: parent.width
            text: t ? t.title : "Balladeer"
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            color: Theme.highlightColor
        }
        Label {
            width: parent.width
            text: t ? t.subtitle : ""
            visible: text.length > 0
            truncationMode: TruncationMode.Fade
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryColor
        }
    }

    CoverActionList {
        enabled: t !== null
        CoverAction {
            iconSource: player.playing ? "image://theme/icon-cover-pause" : "image://theme/icon-cover-play"
            onTriggered: player.toggle()
        }
        CoverAction {
            iconSource: "image://theme/icon-cover-next-song"
            onTriggered: player.next()
        }
    }
}
