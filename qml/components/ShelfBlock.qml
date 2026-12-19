import QtQuick 2.0
import Sailfish.Silica 1.0

// A shelf as a short vertical list: easy to read on the Callback's small screen and easy
// to walk with the d-pad. "Show all" opens the rest.
Column {
    id: block
    property var shelf: ({ title: "", items: [] })
    property int limit: 4
    width: parent ? parent.width : 0

    SectionHeader {
        text: block.shelf.title || ""
        visible: text.length > 0
    }

    Repeater {
        model: Math.min(block.shelf.items ? block.shelf.items.length : 0, block.limit)
        ItemRow {
            width: block.width
            item: block.shelf.items[index]
            siblings: block.shelf.items
            listIndex: index
        }
    }

    BackgroundItem {
        visible: (block.shelf.items && block.shelf.items.length > block.limit) || !!block.shelf.more
        width: block.width
        height: Theme.itemSizeExtraSmall
        onClicked: app.openMore(block.shelf)
        Label {
            anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
            text: qsTr("Show all")
            font.pixelSize: Theme.fontSizeSmall
            color: parent.highlighted ? Theme.highlightColor : Theme.secondaryHighlightColor
        }
    }
}
