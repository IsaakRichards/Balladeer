import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "queue"

    SilicaListView {
        id: view
        anchors.fill: parent
        model: player.queue
        currentIndex: player.index

        Component.onCompleted: positionViewAtIndex(Math.max(0, player.index), ListView.Beginning)

        PullDownMenu {
            MenuItem {
                text: qsTr("Save queue as playlist…")
                enabled: player.queue.count > 0
                onClicked: app.addToPlaylist(player.queueTracks())
            }
            MenuItem {
                text: qsTr("Shuffle upcoming")
                onClicked: player.shuffleUpcoming()
            }
            MenuItem {
                text: qsTr("Clear upcoming")
                onClicked: player.clearUpcoming()
            }
            MenuItem {
                text: app.backend.settings.autoRadio ? qsTr("Autoplay similar: on") : qsTr("Autoplay similar: off")
                onClicked: app.backend.setSetting("autoRadio", !app.backend.settings.autoRadio)
            }
        }

        header: PageHeader {
            title: qsTr("Queue")
            description: player.queue.count ? qsTr("%1 of %2").arg(player.index + 1).arg(player.queue.count) : ""
        }

        delegate: ItemRow {
            width: view.width
            item: JSON.parse(model.json)
            listIndex: index
            queueMode: true
            opacity: index < player.index ? 0.55 : 1
        }

        footer: Item {
            width: view.width
            height: Theme.itemSizeSmall
            BusyIndicator {
                anchors.centerIn: parent
                running: player.fetchingMore
                size: BusyIndicatorSize.Small
            }
        }

        ViewPlaceholder {
            enabled: player.queue.count === 0
            text: qsTr("Queue is empty")
        }
        VerticalScrollDecorator { }
    }
}
