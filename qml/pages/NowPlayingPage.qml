import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "nowPlaying"

    readonly property var t: player.current
    readonly property bool downloaded: t !== null && app.backend.downloadsRevision >= 0 && app.backend.downloaded[t.videoId] === true

    function sleepLabel() {
        if (player.stopAfterCurrent) return qsTr("Sleep: end of song")
        if (player.sleepMinutes > 0) return qsTr("Sleep: %1 min").arg(player.sleepMinutes)
        return ""
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem {
                text: qsTr("Sleep timer…")
                onClicked: pageStack.push(sleepDialog)
            }
            MenuItem {
                text: qsTr("Playback speed: %1×").arg(app.backend.settings.speed || 1)
                onClicked: {
                    var steps = [1.0, 1.25, 1.5, 0.75]
                    var cur = app.backend.settings.speed || 1.0
                    var i = steps.indexOf(cur)
                    app.backend.setSetting("speed", steps[(i + 1) % steps.length])
                }
            }
            MenuItem {
                visible: page.t !== null
                text: qsTr("Add to playlist…")
                onClicked: app.addToPlaylist([page.t])
            }
            MenuItem {
                visible: page.t !== null
                text: qsTr("Start radio from this song")
                onClicked: player.playRadio(page.t.videoId, null)
            }
            MenuItem {
                visible: page.t !== null && !!page.t.album && !!page.t.album.id
                text: qsTr("Go to album")
                onClicked: app.openAlbum(page.t)
            }
            MenuItem {
                visible: page.t !== null && !!page.t.artists && page.t.artists.length > 0
                text: qsTr("Go to artist")
                onClicked: app.openArtist(page.t)
            }
        }

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader {
                title: qsTr("Now playing")
                description: page.sleepLabel()
            }

            Thumb {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 4 * Theme.horizontalPageMargin, page.height * 0.38)
                height: width
                source: page.t ? (page.t.thumb || "").replace(/=w\d+-h\d+.*$/, "=w544-h544-l90-rj")
                                                .replace("/sddefault.jpg", "/hqdefault.jpg") : ""
            }

            Column {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                Label {
                    width: parent.width
                    text: page.t ? page.t.title : ""
                    horizontalAlignment: Text.AlignHCenter
                    truncationMode: TruncationMode.Fade
                    color: Theme.highlightColor
                    font.pixelSize: Theme.fontSizeLarge
                }
                Label {
                    width: parent.width
                    text: page.t ? page.t.subtitle : ""
                    horizontalAlignment: Text.AlignHCenter
                    truncationMode: TruncationMode.Fade
                    color: Theme.secondaryHighlightColor
                    font.pixelSize: Theme.fontSizeSmall
                }
            }

            Slider {
                id: seek
                width: parent.width
                minimumValue: 0
                maximumValue: Math.max(1, player.duration)
                enabled: player.duration > 0
                valueText: app.formatTime(down ? sliderValue : player.position) + " / " + app.formatTime(player.duration)
                onReleased: player.seek(sliderValue)
            }
            Binding { target: seek; property: "value"; value: player.position; when: !seek.down }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingLarge
                IconButton {
                    icon.source: "image://theme/icon-m-previous"
                    onClicked: player.previous()
                }
                IconButton {
                    icon.source: player.playing ? "image://theme/icon-l-pause" : "image://theme/icon-l-play"
                    onClicked: player.toggle()
                    BusyIndicator {
                        anchors.centerIn: parent
                        running: player.buffering
                        size: BusyIndicatorSize.Medium
                    }
                }
                IconButton {
                    icon.source: "image://theme/icon-m-next"
                    onClicked: player.next()
                }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingSmall
                IconButton {
                    icon.source: player.liked ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
                    onClicked: player.toggleLike()
                }
                IconButton {
                    icon.source: "image://theme/icon-m-shuffle"
                    highlighted: player.shuffle || down
                    onClicked: player.setShuffle(!player.shuffle)
                }
                IconButton {
                    icon.source: "image://theme/icon-m-repeat"
                    highlighted: player.repeatMode > 0 || down
                    onClicked: player.cycleRepeat()
                    Label {
                        visible: player.repeatMode === 2
                        anchors { right: parent.right; top: parent.top; margins: Theme.paddingSmall }
                        text: "1"
                        font.pixelSize: Theme.fontSizeTiny
                        font.bold: true
                        color: Theme.highlightColor
                    }
                }
                IconButton {
                    icon.source: page.downloaded ? "image://theme/icon-m-cloud-download" : "image://theme/icon-m-download"
                    highlighted: page.downloaded || down
                    onClicked: {
                        if (!page.t) return
                        if (page.downloaded) app.toast(qsTr("Already downloaded"))
                        else app.backend.download([page.t])
                    }
                }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingMedium
                Button {
                    text: qsTr("Queue")
                    preferredWidth: Theme.buttonWidthExtraSmall || Theme.buttonWidthSmall
                    onClicked: pageStack.push(Qt.resolvedUrl("QueuePage.qml"))
                }
                Button {
                    text: qsTr("Lyrics")
                    enabled: page.t !== null
                    preferredWidth: Theme.buttonWidthExtraSmall || Theme.buttonWidthSmall
                    onClicked: pageStack.push(Qt.resolvedUrl("LyricsPage.qml"))
                }
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                horizontalAlignment: Text.AlignHCenter
                visible: player.offline
                text: qsTr("Playing from download")
                font.pixelSize: Theme.fontSizeTiny
                color: Theme.secondaryColor
            }
        }
        VerticalScrollDecorator { }
    }

    Component {
        id: sleepDialog
        Page {
            SilicaListView {
                anchors.fill: parent
                header: PageHeader { title: qsTr("Sleep timer") }
                model: [
                    { label: qsTr("Off"), minutes: 0 },
                    { label: qsTr("End of this song"), minutes: -1 },
                    { label: qsTr("15 minutes"), minutes: 15 },
                    { label: qsTr("30 minutes"), minutes: 30 },
                    { label: qsTr("45 minutes"), minutes: 45 },
                    { label: qsTr("1 hour"), minutes: 60 },
                    { label: qsTr("2 hours"), minutes: 120 }
                ]
                delegate: BackgroundItem {
                    width: parent.width
                    onClicked: {
                        player.stopAfterCurrent = modelData.minutes === -1
                        player.sleepMinutes = Math.max(0, modelData.minutes)
                        pageStack.pop()
                    }
                    Label {
                        x: Theme.horizontalPageMargin
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.label
                        color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }
                }
            }
        }
    }
}
