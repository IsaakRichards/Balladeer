import QtQuick 2.0
import Sailfish.Silica 1.0

// Synced lyrics follow the song (tap a line to jump there); plain lyrics just scroll.
Page {
    id: page
    objectName: "lyrics"

    property string videoId: ""
    property var lyrics: null
    property bool loading: false
    property int activeLine: -1

    function load() {
        var t = player.current
        if (!t) return
        videoId = t.videoId
        loading = true
        lyrics = null
        app.backend.req("lyrics", [t], function (r) {
            if (t.videoId !== page.videoId) return
            lyrics = r
            loading = false
        }, function () { loading = false; lyrics = { synced: false, lines: [], text: "", source: "" } })
    }

    function updateLine() {
        if (!lyrics || !lyrics.synced) return
        var pos = player.position + 300
        var lines = lyrics.lines
        var i = activeLine
        if (i < 0 || i >= lines.length || lines[i].time > pos) i = -1
        while (i + 1 < lines.length && lines[i + 1].time <= pos) i++
        if (i !== activeLine) {
            activeLine = i
            if (i >= 0 && !syncedView.moving) syncedView.positionViewAtIndex(i, ListView.Center)
        }
    }

    Component.onCompleted: load()
    Connections {
        target: player
        onCurrentChanged: if (player.current && player.current.videoId !== page.videoId) page.load()
        onPositionChanged: page.updateLine()
    }

    SilicaListView {
        id: syncedView
        anchors.fill: parent
        visible: !!(page.lyrics && page.lyrics.synced)
        model: page.lyrics && page.lyrics.synced ? page.lyrics.lines : []
        header: PageHeader {
            title: player.current ? player.current.title : qsTr("Lyrics")
            description: page.lyrics ? page.lyrics.source : ""
        }
        delegate: BackgroundItem {
            width: syncedView.width
            height: line.height + Theme.paddingMedium
            onClicked: player.seek(modelData.time)
            Label {
                id: line
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.text || "\u266a"
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: index === page.activeLine ? Theme.fontSizeLarge : Theme.fontSizeMedium
                color: index === page.activeLine ? Theme.highlightColor
                       : (index < page.activeLine ? Theme.secondaryColor : Theme.primaryColor)
            }
        }
        VerticalScrollDecorator { }
    }

    SilicaFlickable {
        anchors.fill: parent
        visible: !syncedView.visible
        contentHeight: col.height + Theme.paddingLarge
        Column {
            id: col
            width: parent.width
            PageHeader {
                title: player.current ? player.current.title : qsTr("Lyrics")
                description: page.lyrics ? page.lyrics.source : ""
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                text: page.lyrics ? page.lyrics.text : ""
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeMedium
            }
        }
        ViewPlaceholder {
            enabled: !page.loading && page.lyrics !== null && !page.lyrics.text && !page.lyrics.synced
            text: qsTr("No lyrics found")
        }
        VerticalScrollDecorator { }
    }

    BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: page.loading
    }
}
