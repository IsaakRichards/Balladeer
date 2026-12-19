import QtQuick 2.0
import Sailfish.Silica 1.0

// Square artwork with a quiet placeholder while it loads (or when offline).
Item {
    id: root
    property alias source: img.source
    property string fallbackIcon: "image://theme/icon-m-music"

    Rectangle {
        anchors.fill: parent
        radius: Theme.paddingSmall / 2
        color: Theme.rgba(Theme.primaryColor, 0.08)
        visible: img.status !== Image.Ready
        Image {
            anchors.centerIn: parent
            source: root.fallbackIcon
            width: Math.min(parent.width * 0.6, Theme.iconSizeMedium)
            height: width
            sourceSize.width: width
            sourceSize.height: height
            opacity: 0.5
        }
    }
    Image {
        id: img
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        sourceSize.width: width
        sourceSize.height: height
        smooth: true
        visible: status === Image.Ready
    }
}
