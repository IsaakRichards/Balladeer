import QtQuick 2.0
import Sailfish.Silica 1.0

Page {
    id: page
    objectName: "settings"

    property var s: app.backend.settings
    property string diagText: ""
    property bool diagRunning: false

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            PageHeader { title: qsTr("Settings") }

            SectionHeader { text: qsTr("Playback") }
            ComboBox {
                label: qsTr("Audio quality")
                description: qsTr("AAC plays on every Sailfish phone. Opus sounds a bit better at the same size.")
                readonly property var keys: ["high", "opus", "low"]
                currentIndex: Math.max(0, keys.indexOf(page.s.quality))
                menu: ContextMenu {
                    MenuItem { text: qsTr("High (AAC 128k)") }
                    MenuItem { text: qsTr("High (Opus 160k)") }
                    MenuItem { text: qsTr("Data saver (48k)") }
                }
                onCurrentIndexChanged: if (keys[currentIndex] !== page.s.quality) app.backend.setSetting("quality", keys[currentIndex])
            }
            TextSwitch {
                text: qsTr("Normalize volume")
                description: qsTr("Turns loud tracks down to YouTube Music's reference level.")
                checked: !!page.s.normalize
                onClicked: app.backend.setSetting("normalize", checked)
            }
            TextSwitch {
                text: qsTr("Autoplay similar songs")
                description: qsTr("When the queue ends, keep going with a radio of the last song.")
                checked: !!page.s.autoRadio
                onClicked: app.backend.setSetting("autoRadio", checked)
            }

            SectionHeader { text: qsTr("Streams") }
            TextSwitch {
                text: qsTr("Update stream clients daily")
                description: qsTr("Fetches clients.json from the Balladeer repo, so a YouTube change can be fixed without a new build.")
                checked: !!page.s.updateClients
                onClicked: app.backend.setSetting("updateClients", checked)
            }
            TextSwitch {
                text: qsTr("Fall back to yt-dlp")
                description: qsTr("Used only if it is installed (pip3 install --user yt-dlp) and the built-in clients fail.")
                checked: !!page.s.ytdlpFallback
                onClicked: app.backend.setSetting("ytdlpFallback", checked)
            }
            ButtonLayout {
                Button {
                    text: qsTr("Test streaming")
                    enabled: !page.diagRunning
                    onClicked: {
                        page.diagRunning = true
                        page.diagText = qsTr("Testing…")
                        app.backend.req("diagnose", [], function (r) {
                            page.diagRunning = false
                            page.diagText = r.ok ? qsTr("Works via %1 (itag %2)").arg(r.client).arg(r.itag)
                                                 : qsTr("Failed: %1").arg(r.error)
                        }, function (err) { page.diagRunning = false; page.diagText = err })
                    }
                }
                Button {
                    text: qsTr("Update clients now")
                    onClicked: app.backend.req("update_clients", [], function (r) {
                        page.diagText = (r.updated ? qsTr("Updated: ") : qsTr("Up to date: ")) + r.clients.join(", ")
                    })
                }
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                visible: text.length > 0
                text: page.diagText
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
            }

            SectionHeader { text: qsTr("Content") }
            TextField {
                width: parent.width
                label: qsTr("Country (e.g. US)")
                text: page.s.gl || "US"
                inputMethodHints: Qt.ImhUppercaseOnly | Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-enter-close"
                EnterKey.onClicked: focus = false
                onActiveFocusChanged: if (!activeFocus && text.length === 2 && text !== page.s.gl) app.backend.setSetting("gl", text.toUpperCase())
            }
            TextField {
                width: parent.width
                label: qsTr("Language (e.g. en)")
                text: page.s.hl || "en"
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-enter-close"
                EnterKey.onClicked: focus = false
                onActiveFocusChanged: if (!activeFocus && text.length >= 2 && text !== page.s.hl) app.backend.setSetting("hl", text)
            }

            SectionHeader { text: qsTr("Privacy") }
            TextSwitch {
                text: qsTr("Keep listening history")
                description: qsTr("Stored only on this phone.")
                checked: page.s.historyEnabled !== false
                onClicked: app.backend.setSetting("historyEnabled", checked)
            }
            ButtonLayout {
                Button {
                    text: qsTr("Clear history")
                    onClicked: Remorse.popupAction(page, qsTr("History cleared"), function () {
                        app.backend.req("library_call", ["clear_history"])
                    })
                }
                Button {
                    text: qsTr("Clear searches")
                    onClicked: app.backend.req("library_call", ["clear_searches"], function () { app.toast(qsTr("Search history cleared")) })
                }
            }

            SectionHeader { text: qsTr("Keypad") }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                text: qsTr("D-pad moves the highlight, Select taps (hold for the item menu), * opens the page menu, # shows all keys. 5 / 4 / 6 play-pause, previous, next from anywhere. Key bindings are shared with the FinTune 8020 edition.")
            }
            ButtonLayout {
                Button {
                    text: qsTr("Re-learn keys")
                    onClicked: dpad.startLearning()
                }
            }

            SectionHeader { text: qsTr("About") }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                text: qsTr("Balladeer — a Sailfish OS port of OpenTune, the YouTube Music client, built for the Commodore Callback 8020. No sign-in: likes, playlists and downloads stay on this phone. Downloads go to %1. Synced lyrics from LRCLIB. GPLv3.").arg(page.s.downloadDir || "~/Music/Balladeer")
            }
        }
        VerticalScrollDecorator { }
    }
}
