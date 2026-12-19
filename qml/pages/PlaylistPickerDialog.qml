import QtQuick 2.0
import Sailfish.Silica 1.0

// Add songs to one of your own playlists, or a new one.
Page {
    id: page
    property var tracks: []
    property var playlists: []
    property bool closeWhenBack: false

    onStatusChanged: if (status === PageStatus.Active && closeWhenBack) pageStack.pop()

    function addTo(pid, name) {
        app.backend.req("library_call", ["add_to_playlist", pid, tracks], function () {
            app.toast(qsTr("Added to %1").arg(name))
        })
        pageStack.pop()
    }

    Component.onCompleted: app.backend.req("library_call", ["playlists"], function (r) { playlists = r })

    SilicaListView {
        id: view
        anchors.fill: parent
        model: page.playlists
        header: Column {
            width: view.width
            PageHeader {
                title: qsTr("Add to playlist")
                description: qsTr("%n songs", "", page.tracks.length)
            }
            BackgroundItem {
                width: parent.width
                height: Theme.itemSizeSmall
                onClicked: {
                    var d = pageStack.push(Qt.resolvedUrl("NameDialog.qml"), { name: "" })
                    d.accepted.connect(function () {
                        app.backend.req("library_call", ["create_playlist", d.name], function (pid) {
                            app.backend.req("library_call", ["add_to_playlist", pid, page.tracks], function () {
                                app.toast(qsTr("Added to %1").arg(d.name))
                            })
                        })
                        page.closeWhenBack = true
                    })
                }
                Label {
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("New playlist…")
                    color: parent.highlighted ? Theme.highlightColor : Theme.secondaryHighlightColor
                }
            }
        }
        delegate: BackgroundItem {
            width: view.width
            height: Theme.itemSizeSmall
            onClicked: page.addTo(modelData.id, modelData.name)
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.name
                truncationMode: TruncationMode.Fade
                color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
            }
        }
    }
}
