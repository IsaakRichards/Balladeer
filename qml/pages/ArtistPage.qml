import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "artist"

    property var item: ({})
    property var info: null
    property bool loading: true
    property bool saved: false
    property string error: ""

    Component.onCompleted: {
        app.backend.req("page", [item], function (r) {
            info = r
            saved = r.saved
            loading = false
        }, function (err) { loading = false; error = err })
    }

    function toggleSave() {
        saved = !saved
        app.backend.req("save_item", [{ type: "artist", browseId: info.browseId, title: info.title,
                                         subtitle: info.subscribers || "", thumb: info.thumb }, saved])
        app.toast(saved ? qsTr("Saved to library") : qsTr("Removed from library"))
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        PullDownMenu {
            visible: page.info !== null
            MenuItem {
                text: page.saved ? qsTr("Remove from library") : qsTr("Save to library")
                onClicked: page.toggleSave()
            }
            MenuItem {
                visible: !!(page.info && page.info.radioId)
                text: qsTr("Artist radio")
                onClicked: player.playRadio(null, page.info.radioId)
            }
            MenuItem {
                visible: !!(page.info && page.info.shuffleId)
                text: qsTr("Shuffle songs")
                onClicked: player.playRadio(null, page.info.shuffleId)
            }
        }

        Column {
            id: column
            width: parent.width

            PageHeader {
                title: page.info ? page.info.title : (page.item.title || "")
                description: page.info ? page.info.subscribers : ""
            }
            Item {
                width: parent.width
                height: art.height + Theme.paddingLarge
                visible: page.info !== null
                Thumb {
                    id: art
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width * 0.5, Theme.itemSizeHuge * 2)
                    height: width
                    source: page.info ? page.info.thumb : ""
                    fallbackIcon: "image://theme/icon-m-person"
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: page.info !== null
                spacing: Theme.paddingLarge
                IconButton {
                    icon.source: "image://theme/icon-m-shuffle"
                    visible: !!(page.info && page.info.shuffleId)
                    onClicked: player.playRadio(null, page.info.shuffleId)
                }
                IconButton {
                    icon.source: "image://theme/icon-m-media-radio"
                    visible: !!(page.info && page.info.radioId)
                    onClicked: player.playRadio(null, page.info.radioId)
                }
                IconButton {
                    icon.source: page.saved ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
                    onClicked: page.toggleSave()
                }
            }
            Repeater {
                model: page.info ? page.info.shelves : []
                ShelfBlock { shelf: modelData; limit: modelData.kind === "musicShelfRenderer" ? 5 : 4 }
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                visible: !!(page.info && page.info.description)
                text: page.info ? page.info.description : ""
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }
        }

        ViewPlaceholder {
            enabled: !page.loading && page.info === null
            text: qsTr("Couldn't open artist")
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
