import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

// Everything kept on the phone. Works offline.
Page {
    id: page
    objectName: "library"

    property var lib: null

    function reload() {
        app.backend.req("library_view", [], function (r) { lib = r })
    }

    onStatusChanged: if (status === PageStatus.Activating) reload()

    function count(key) { return lib && lib[key] ? lib[key].length : 0 }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem {
                text: qsTr("New playlist…")
                onClicked: {
                    var d = pageStack.push(Qt.resolvedUrl("NameDialog.qml"), { name: "" })
                    d.accepted.connect(function () {
                        app.backend.req("library_call", ["create_playlist", d.name], page.reload)
                    })
                }
            }
        }

        Column {
            id: column
            width: parent.width

            PageHeader { title: qsTr("Library") }

            Repeater {
                model: [
                    { key: "liked", label: qsTr("Liked songs"), icon: "image://theme/icon-m-favorite-selected" },
                    { key: "downloads", label: qsTr("Downloads"), icon: "image://theme/icon-m-cloud-download" },
                    { key: "history", label: qsTr("History"), icon: "image://theme/icon-m-history" },
                    { key: "mostPlayed", label: qsTr("Most played"), icon: "image://theme/icon-m-media-songs" }
                ]
                BackgroundItem {
                    width: column.width
                    height: Theme.itemSizeSmall
                    onClicked: pageStack.push(Qt.resolvedUrl("TrackListPage.qml"),
                                              { title: modelData.label, source: modelData.key })
                    Image {
                        id: icon
                        x: Theme.horizontalPageMargin
                        anchors.verticalCenter: parent.verticalCenter
                        source: modelData.icon
                        width: Theme.iconSizeMedium; height: width
                        sourceSize.width: width; sourceSize.height: height
                    }
                    Label {
                        anchors {
                            left: icon.right; leftMargin: Theme.paddingMedium
                            right: n.left; verticalCenter: parent.verticalCenter
                        }
                        text: modelData.label
                        color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }
                    Label {
                        id: n
                        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                        text: modelData.key === "history" || modelData.key === "mostPlayed" ? "" : page.count(modelData.key)
                        color: Theme.secondaryColor
                        font.pixelSize: Theme.fontSizeSmall
                    }
                }
            }

            SectionHeader { text: qsTr("Your playlists"); visible: page.count("mine") > 0 }
            Repeater {
                model: page.lib ? page.lib.mine : []
                BackgroundItem {
                    width: column.width
                    height: Theme.itemSizeSmall
                    onClicked: pageStack.push(Qt.resolvedUrl("TrackListPage.qml"),
                                              { title: modelData.name, source: "local", localPlaylistId: modelData.id })
                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.name + "  \u00b7  " + qsTr("%n songs", "", modelData.count)
                        truncationMode: TruncationMode.Fade
                        color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }
                }
            }

            ShelfBlock {
                visible: page.count("playlists") > 0
                shelf: ({ "title": qsTr("Saved playlists"), "items": page.lib ? page.lib.playlists : [] })
                limit: 50
            }
            ShelfBlock {
                visible: page.count("albums") > 0
                shelf: ({ "title": qsTr("Saved albums"), "items": page.lib ? page.lib.albums : [] })
                limit: 50
            }
            ShelfBlock {
                visible: page.count("artists") > 0
                shelf: ({ "title": qsTr("Saved artists"), "items": page.lib ? page.lib.artists : [] })
                limit: 50
            }
        }
        VerticalScrollDecorator { }
    }
}
