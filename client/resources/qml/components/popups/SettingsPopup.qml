import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtCore
import PxOpen 1.0

Item {
    id: settingsPopup
    objectName: "SettingsPopup"

    property var mainWindow
    property var logServiceObj: (typeof logService !== "undefined") ? logService : null
    signal closeRequested()

    Component.onCompleted: { if (logServiceObj) logServiceObj.refreshLogSize() }

    Timer {
        interval: 2000
        repeat: true
        running: settingsTabs.currentIndex === 1 && logServiceObj !== null
        onTriggered: { if (logServiceObj) logServiceObj.refreshLogSize() }
    }

    anchors.fill: parent
    z: 999999

    Settings {
        id: appSettings
        category: "general"
        property bool restoreLastFullscreen: false
    }

    component CheckRow: RowLayout {
        id: checkRow
        property bool checked: false
        property string label: ""
        property string description: ""
        signal toggled()

        Layout.fillWidth: true
        spacing: 12

        Rectangle {
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            radius: 2
            color: checkRow.checked ? NxStyle.accent : NxStyle.surface
            border.color: checkRow.checked ? NxStyle.accentHover : NxStyle.borderStrong
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: "✓"
                color: "white"
                font.pixelSize: 14
                font.bold: true
                visible: checkRow.checked
            }

            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    checkRow.checked = !checkRow.checked
                    checkRow.toggled()
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: checkRow.label
                color: NxStyle.text
                font.pixelSize: 13
                wrapMode: Text.WordWrap
                Layout.fillWidth: true

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        checkRow.checked = !checkRow.checked
                        checkRow.toggled()
                    }
                }
            }

            Text {
                visible: checkRow.description !== ""
                text: checkRow.description
                color: NxStyle.textMuted
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
    }

    // Dim the rest of the window, like AboutPopup.
    Rectangle {
        anchors.fill: parent
        color: "#000000AA"

        MouseArea {
            anchors.fill: parent
            onClicked: settingsPopup.closeRequested()
        }
    }

    Rectangle {
        id: container
        width: Math.min(600, settingsPopup.mainWindow ? settingsPopup.mainWindow.width - 40 : 600)
        height: 500
        radius: 8
        color: NxStyle.surfaceAlt
        border.color: NxStyle.borderStrong
        border.width: 1
        anchors.centerIn: parent

        // Absorb clicks on non-interactive parts of the dialog. Without this
        // shield, clicks on labels, gaps, or the dialog background fall through
        // to the dimming MouseArea behind it and close the dialog.
        MouseArea {
            anchors.fill: parent
            onClicked: {} // keep the dialog open
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Text {
                    text: "Settings"
                    color: NxStyle.text
                    font.pixelSize: 22
                    font.bold: true
                    Layout.fillWidth: true
                }

                Image {
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                    fillMode: Image.PreserveAspectFit
                    source: "qrc:/app/assets/icons/nx/close.svg"
                    opacity: closeArea.containsMouse ? 1.0 : 0.55

                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: settingsPopup.closeRequested()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: NxStyle.border
            }

            TabBar {
                id: settingsTabs
                Layout.fillWidth: true
                TabButton { text: "General" }
                TabButton { text: "Logging" }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: settingsTabs.currentIndex

                // ---- General ----
                Item {
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        CheckRow {
                            checked: appSettings.restoreLastFullscreen
                            label: "Open last view in fullscreen on startup (Kiosk Mode)"
                            onToggled: appSettings.restoreLastFullscreen = !appSettings.restoreLastFullscreen
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // ---- Logging ----
                Item {
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 12

                        CheckRow {
                            checked: logServiceObj ? logServiceObj.enabled : false
                            label: "Enable troubleshooting log"
                            description: "Writes diagnostic messages to a text file."
                            onToggled: {
                                if (logServiceObj)
                                    logServiceObj.enabled = !logServiceObj.enabled
                            }
                        }

                        Text {
                            text: "Log categories"
                            color: NxStyle.textMuted
                            font.pixelSize: 12
                            font.bold: true
                        }

                        CheckRow {
                            checked: logServiceObj ? logServiceObj.logDecode : false
                            label: "Hardware decoding"
                            description: "Decoder selection, fallbacks, and HW device failures."
                            onToggled: {
                                if (logServiceObj)
                                    logServiceObj.logDecode = !logServiceObj.logDecode
                            }
                        }

                        CheckRow {
                            checked: logServiceObj ? logServiceObj.logStream : false
                            label: "Stream events"
                            description: "Inputs opened, open failures, and stream start/stop."
                            onToggled: {
                                if (logServiceObj)
                                    logServiceObj.logStream = !logServiceObj.logStream
                            }
                        }

                        CheckRow {
                            checked: logServiceObj ? logServiceObj.logStats : false
                            label: "Statistics"
                            description: "Per-second resolution, FPS, bitrate, and codec updates."
                            onToggled: {
                                if (logServiceObj)
                                    logServiceObj.logStats = !logServiceObj.logStats
                            }
                        }

                        CheckRow {
                            checked: logServiceObj ? logServiceObj.logDiscovery : false
                            label: "Server discovery"
                            description: "Frigate servers found on the network."
                            onToggled: {
                                if (logServiceObj)
                                    logServiceObj.logDiscovery = !logServiceObj.logDiscovery
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: "Log file: " + (logServiceObj ? logServiceObj.filePath : "")
                            color: NxStyle.textMuted
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }

                        Text {
                            Layout.fillWidth: true
                            text: "Log size: " + (logServiceObj ? logServiceObj.logSize : "—")
                            color: NxStyle.textMuted
                            font.pixelSize: 11
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Button {
                                text: "Open log file"
                                onClicked: { if (logServiceObj) logServiceObj.openLogFile() }
                            }

                            Button {
                                text: "Clear log"
                                onClicked: {
                                    if (logServiceObj) {
                                        logServiceObj.clearLog()
                                        logServiceObj.refreshLogSize()
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }

                Button {
                    text: "Close"
                    Layout.preferredWidth: 90
                    Layout.preferredHeight: 30
                    onClicked: settingsPopup.closeRequested()
                }
            }
        }
    }
}
