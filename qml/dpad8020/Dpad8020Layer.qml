import QtQuick 2.0
import Sailfish.Silica 1.0
import Dpad8020Native 1.0

// fintube8020 — the visible half of the d-pad layer: focus ring, pulley-menu list, key help,
// key-learning prompts and toasts. All logic lives in the C++ Dpad8020 item; it re-parents
// itself on top of the window, so this file only draws.
Dpad8020 {
    id: nav

    // ---------------------------------------------------------------- focus ring
    Rectangle {
        id: ring
        visible: nav.ringVisible && nav.mode === "nav" && nav.focusRect.width > 0
        x: nav.focusRect.x - border.width
        y: nav.focusRect.y - border.width
        width: nav.focusRect.width + 2 * border.width
        height: nav.focusRect.height + 2 * border.width
        radius: Theme.paddingSmall
        color: Theme.rgba(Theme.highlightBackgroundColor, 0.18)
        border.color: Theme.highlightColor
        border.width: Math.max(2, Math.round(Theme.paddingSmall / 2))
        Behavior on x { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Behavior on y { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Behavior on width { NumberAnimation { duration: 90 } }
        Behavior on height { NumberAnimation { duration: 90 } }
    }

    // ------------------------------------------------------ shared overlay chrome
    Rectangle {
        anchors.fill: parent
        visible: nav.mode !== "nav"
        color: Theme.rgba("black", 0.75)
    }

    // ------------------------------------------------- pulley menu, as a keypad list
    Column {
        visible: nav.mode === "menu"
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.horizontalPageMargin
        spacing: Theme.paddingSmall

        Label {
            width: parent.width
            text: "Menu"
            color: Theme.secondaryHighlightColor
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
        }
        Repeater {
            model: nav.menuModel
            Rectangle {
                width: parent.width
                height: Theme.itemSizeExtraSmall
                radius: Theme.paddingSmall
                color: index === nav.menuIndex ? Theme.rgba(Theme.highlightBackgroundColor, 0.45)
                                               : "transparent"
                border.width: index === nav.menuIndex ? 2 : 0
                border.color: Theme.highlightColor
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 2 * Theme.paddingMedium
                    horizontalAlignment: Text.AlignHCenter
                    truncationMode: TruncationMode.Fade
                    text: modelData
                    color: index === nav.menuIndex ? Theme.highlightColor : Theme.primaryColor
                }
            }
        }
    }

    // ------------------------------------------------------------------- key help
    Flickable {
        visible: nav.mode === "help"
        anchors.fill: parent
        anchors.margins: Theme.horizontalPageMargin
        contentHeight: helpCol.height
        clip: true
        Column {
            id: helpCol
            width: parent.width
            spacing: Theme.paddingSmall
            Label {
                width: parent.width
                text: "Keypad controls"
                color: Theme.highlightColor
                font.pixelSize: Theme.fontSizeLarge
            }
            Repeater {
                model: nav.helpModel
                Row {
                    width: helpCol.width
                    spacing: Theme.paddingMedium
                    Label {
                        width: helpCol.width * 0.35
                        text: modelData.keys
                        color: Theme.highlightColor
                        font.pixelSize: Theme.fontSizeExtraSmall
                        wrapMode: Text.Wrap
                    }
                    Label {
                        width: helpCol.width * 0.65 - Theme.paddingMedium
                        text: modelData.label
                        font.pixelSize: Theme.fontSizeExtraSmall
                        wrapMode: Text.Wrap
                    }
                }
            }
            Label {
                width: parent.width
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeTiny
                color: Theme.secondaryColor
                text: "Hold Help to re-learn the keys. Last key: " + nav.lastKey
                      + "\nBindings live in ~/.config/fintube8020/keys.ini"
            }
        }
    }

    // ---------------------------------------------------------------- key learning
    Column {
        visible: nav.mode === "learn"
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.horizontalPageMargin
        spacing: Theme.paddingMedium
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Theme.secondaryHighlightColor
            font.pixelSize: Theme.fontSizeSmall
            text: "Keypad setup"
        }
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Theme.highlightColor
            font.pixelSize: Theme.fontSizeLarge
            text: "Press the key for:\n" + nav.learnPrompt
        }
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Theme.secondaryColor
            font.pixelSize: Theme.fontSizeExtraSmall
            text: "Wait " + nav.learnSecondsLeft + " s to keep the current key"
        }
    }

    // --------------------------------------------------------------------- toasts
    Rectangle {
        id: toastBox
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.itemSizeLarge
        width: Math.min(parent.width - 2 * Theme.horizontalPageMargin, toastLabel.implicitWidth + 2 * Theme.paddingLarge)
        height: toastLabel.implicitHeight + 2 * Theme.paddingMedium
        radius: Theme.paddingSmall
        color: Theme.rgba(Theme.highlightDimmerColor, 0.92)
        opacity: 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Label {
            id: toastLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, toastBox.parent.width - 2 * Theme.horizontalPageMargin - 2 * Theme.paddingLarge)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeSmall
        }
        Timer { id: toastTimer; interval: 2200; onTriggered: toastBox.opacity = 0 }
    }

    onToast: {
        toastLabel.text = message
        toastBox.opacity = 1
        toastTimer.restart()
    }
}
