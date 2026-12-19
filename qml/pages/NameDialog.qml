import QtQuick 2.0
import Sailfish.Silica 1.0

Dialog {
    id: dialog
    property alias name: field.text
    canAccept: field.text.trim().length > 0

    Column {
        width: parent.width
        DialogHeader { acceptText: qsTr("Save") }
        TextField {
            id: field
            width: parent.width
            label: qsTr("Playlist name")
            placeholderText: label
            focus: true
            EnterKey.enabled: dialog.canAccept
            EnterKey.iconSource: "image://theme/icon-m-enter-accept"
            EnterKey.onClicked: dialog.accept()
        }
    }
}
