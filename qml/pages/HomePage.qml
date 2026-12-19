import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "home"

    property var shelves: []
    property var chips: []
    property string chipParams: ""
    property string continuation: ""
    property bool loading: false
    property bool loadingMore: false
    property string error: ""

    function load() {
        loading = true
        error = ""
        app.backend.req("home", [chipParams || null], function (r) {
            shelves = r.shelves
            if (!chipParams) chips = r.chips
            continuation = r.continuation || ""
            loading = false
        }, function (err) {
            loading = false
            error = err
        })
    }

    function loadMore() {
        if (!continuation || loadingMore) return
        loadingMore = true
        app.backend.req("more", [continuation], function (r) {
            shelves = shelves.concat(r.shelves)
            continuation = r.continuation || ""
            loadingMore = false
        }, function () { loadingMore = false; continuation = "" })
    }

    Component.onCompleted: load()

    SilicaFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        onAtYEndChanged: if (atYEnd && contentHeight > height) page.loadMore()

        PullDownMenu {
            MenuItem { text: qsTr("Reload"); onClicked: page.load() }
            MenuItem { text: qsTr("Settings"); onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml")) }
            MenuItem { text: qsTr("Explore"); onClicked: pageStack.push(Qt.resolvedUrl("ExplorePage.qml"), { browseId: "FEmusic_explore", title: qsTr("Explore") }) }
            MenuItem { text: qsTr("Library"); onClicked: pageStack.push(Qt.resolvedUrl("LibraryPage.qml")) }
            MenuItem { text: qsTr("Search"); onClicked: pageStack.push(Qt.resolvedUrl("SearchPage.qml")) }
        }

        Column {
            id: column
            width: parent.width

            PageHeader { title: "Balladeer" }

            // Quick entries: on a keypad phone the pulley is one key away, but these are faster.
            Row {
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingMedium
                Button {
                    text: qsTr("Search")
                    preferredWidth: Theme.buttonWidthExtraSmall || Theme.buttonWidthSmall
                    onClicked: pageStack.push(Qt.resolvedUrl("SearchPage.qml"))
                }
                Button {
                    text: qsTr("Library")
                    preferredWidth: Theme.buttonWidthExtraSmall || Theme.buttonWidthSmall
                    onClicked: pageStack.push(Qt.resolvedUrl("LibraryPage.qml"))
                }
            }

            Flow {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                spacing: Theme.paddingSmall
                visible: page.chips.length > 0
                Repeater {
                    model: page.chips
                    BackgroundItem {
                        width: chipLabel.implicitWidth + 2 * Theme.paddingMedium
                        height: Theme.itemSizeExtraSmall * 0.8
                        highlighted: down || page.chipParams === modelData.params
                        onClicked: {
                            page.chipParams = page.chipParams === modelData.params ? "" : modelData.params
                            page.load()
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: "transparent"
                            border.width: 1
                            border.color: parent.highlighted ? Theme.highlightColor : Theme.rgba(Theme.primaryColor, 0.3)
                        }
                        Label {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: modelData.title
                            font.pixelSize: Theme.fontSizeExtraSmall
                            color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                        }
                    }
                }
            }

            Repeater {
                model: page.loading ? [] : page.shelves
                ShelfBlock { shelf: modelData }
            }

            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                running: page.loadingMore
                visible: running
                size: BusyIndicatorSize.Medium
            }
        }

        ViewPlaceholder {
            enabled: !page.loading && page.error.length > 0
            text: qsTr("Couldn't load home")
            hintText: page.error + "\n" + qsTr("Pull down to search, or open your Library for downloads.")
        }

        VerticalScrollDecorator { }
    }

    BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: page.loading
    }
}
