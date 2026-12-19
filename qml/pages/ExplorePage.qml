import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

// Generic YouTube Music browse page: Explore, Charts, New releases, Moods & genres,
// a mood's playlists, or a shelf's "Show all".
Page {
    id: page
    objectName: "explore"

    property string browseId: "FEmusic_explore"
    property string params: ""
    property string title: ""
    property var shelves: []
    property var categories: []
    property string continuation: ""
    property bool loading: true
    property bool loadingMore: false
    property string error: ""

    Component.onCompleted: {
        app.backend.req("explore", [browseId, params || null], function (r) {
            shelves = r.shelves
            categories = r.categories
            continuation = r.continuation || ""
            if (!title) title = r.title
            loading = false
        }, function (err) { loading = false; error = err })
    }

    function loadMore() {
        if (!continuation || loadingMore) return
        loadingMore = true
        app.backend.req("more", [continuation], function (r) {
            shelves = shelves.concat(r.shelves.length ? r.shelves : (r.items.length ? [{ title: "", items: r.items }] : []))
            continuation = r.continuation || ""
            loadingMore = false
        }, function () { loadingMore = false; continuation = "" })
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge
        onAtYEndChanged: if (atYEnd && contentHeight > height) page.loadMore()

        PullDownMenu {
            visible: page.browseId === "FEmusic_explore"
            MenuItem {
                text: qsTr("Moods & genres")
                onClicked: pageStack.push(Qt.resolvedUrl("ExplorePage.qml"), { browseId: "FEmusic_moods_and_genres", title: qsTr("Moods & genres") })
            }
            MenuItem {
                text: qsTr("Charts")
                onClicked: pageStack.push(Qt.resolvedUrl("ExplorePage.qml"), { browseId: "FEmusic_charts", title: qsTr("Charts") })
            }
            MenuItem {
                text: qsTr("New releases")
                onClicked: pageStack.push(Qt.resolvedUrl("ExplorePage.qml"), { browseId: "FEmusic_new_releases", title: qsTr("New releases") })
            }
        }

        Column {
            id: column
            width: parent.width
            PageHeader { title: page.title }

            Repeater {
                model: page.categories
                BackgroundItem {
                    width: column.width
                    height: Theme.itemSizeSmall
                    onClicked: pageStack.push(Qt.resolvedUrl("ExplorePage.qml"),
                                              { browseId: modelData.browseId, params: modelData.params, title: modelData.title })
                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.title
                        truncationMode: TruncationMode.Fade
                        color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }
                }
            }

            Repeater {
                model: page.shelves
                ShelfBlock {
                    shelf: modelData
                    limit: page.shelves.length === 1 ? 200 : 4
                }
            }
            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                running: page.loadingMore
                visible: running
            }
        }

        ViewPlaceholder {
            enabled: !page.loading && page.shelves.length === 0 && page.categories.length === 0
            text: page.error ? qsTr("Couldn't load") : qsTr("Nothing here")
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
