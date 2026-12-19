import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "search"

    property string presetQuery: ""
    property string presetFilter: ""
    property string filter: presetFilter
    property string query: ""
    property var shelves: []
    property var suggestions: []
    property var recent: []
    property string didYouMean: ""
    property bool searching: false
    property bool showResults: false
    property string error: ""

    readonly property var filters: [
        { key: "", label: qsTr("All") },
        { key: "songs", label: qsTr("Songs") },
        { key: "videos", label: qsTr("Videos") },
        { key: "albums", label: qsTr("Albums") },
        { key: "artists", label: qsTr("Artists") },
        { key: "playlists", label: qsTr("Playlists") }
    ]

    function runSearch(q) {
        q = (q || "").trim()
        if (!q) return
        query = q
        field.text = q
        field.focus = false
        showResults = true
        searching = true
        error = ""
        shelves = []
        app.backend.req("search", [q, filter || null], function (r) {
            if (q !== page.query) return
            shelves = r.shelves
            didYouMean = r.didYouMean
            searching = false
        }, function (err) { searching = false; error = err })
    }

    function fetchSuggestions(text) {
        app.backend.req("suggestions", [text], function (r) {
            if (text !== field.text) return
            suggestions = r.suggestions
            if (!text) recent = r.recent
        }, function () { })
    }

    Timer {
        id: suggestTimer
        interval: 350
        onTriggered: page.fetchSuggestions(field.text)
    }

    Component.onCompleted: {
        if (presetQuery) runSearch(presetQuery)
        else fetchSuggestions("")
    }

    onStatusChanged: if (status === PageStatus.Active && !presetQuery && !showResults) field.forceActiveFocus()

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            PageHeader { title: qsTr("Search") }

            SearchField {
                id: field
                width: parent.width
                placeholderText: qsTr("Songs, artists, albums")
                inputMethodHints: Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-search"
                EnterKey.onClicked: page.runSearch(text)
                onTextChanged: {
                    if (activeFocus) page.showResults = false
                    suggestTimer.restart()
                }
            }

            ComboBox {
                id: filterBox
                label: qsTr("Show")
                currentIndex: {
                    for (var i = 0; i < page.filters.length; i++) if (page.filters[i].key === page.filter) return i
                    return 0
                }
                menu: ContextMenu {
                    Repeater {
                        model: page.filters
                        MenuItem { text: modelData.label }
                    }
                }
                onCurrentIndexChanged: {
                    var key = page.filters[currentIndex].key
                    if (key === page.filter) return
                    page.filter = key
                    if (page.query) page.runSearch(page.query)
                }
            }

            // ---------------------------------------------------- suggestions
            Column {
                width: parent.width
                visible: !page.showResults
                SectionHeader {
                    text: field.text ? qsTr("Suggestions") : qsTr("Recent searches")
                    visible: (field.text ? page.suggestions : page.recent).length > 0
                }
                Repeater {
                    model: field.text ? page.suggestions : page.recent
                    BackgroundItem {
                        width: column.width
                        height: Theme.itemSizeSmall
                        onClicked: page.runSearch(modelData)
                        Image {
                            id: sIcon
                            x: Theme.horizontalPageMargin
                            anchors.verticalCenter: parent.verticalCenter
                            source: field.text ? "image://theme/icon-m-search" : "image://theme/icon-m-history"
                            width: Theme.iconSizeSmallPlus; height: width
                            sourceSize.width: width; sourceSize.height: height
                            opacity: 0.6
                        }
                        Label {
                            anchors {
                                left: sIcon.right; leftMargin: Theme.paddingMedium
                                right: parent.right; rightMargin: Theme.horizontalPageMargin
                                verticalCenter: parent.verticalCenter
                            }
                            text: modelData
                            truncationMode: TruncationMode.Fade
                            color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                        }
                    }
                }
            }

            // -------------------------------------------------------- results
            BackgroundItem {
                visible: page.showResults && page.didYouMean.length > 0
                width: parent.width
                height: Theme.itemSizeExtraSmall
                onClicked: page.runSearch(page.didYouMean)
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Did you mean: %1").arg(page.didYouMean)
                    color: Theme.highlightColor
                    font.pixelSize: Theme.fontSizeSmall
                    truncationMode: TruncationMode.Fade
                }
            }

            Repeater {
                model: page.showResults ? page.shelves : []
                ShelfBlock {
                    shelf: modelData
                    limit: page.filter ? 50 : (modelData.kind === "card" ? 3 : 4)
                }
            }
        }

        ViewPlaceholder {
            enabled: page.showResults && !page.searching && page.shelves.length === 0
            text: page.error ? qsTr("Search failed") : qsTr("No results")
            hintText: page.error
        }
        VerticalScrollDecorator { }
    }

    BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: page.searching
    }
}
