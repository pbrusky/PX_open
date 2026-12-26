import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import QtCore
import PxOpen 1.0

ApplicationWindow {
    id: settingsPopup
    objectName: "SettingsPopup"

    width: 600
    height: 500
    title: "Settings"
    color: NxStyle.surfaceAlt

    property var mainWindow
    property var frigateRef
    property var serverLabels: []
    property var logServiceObj: (typeof logService !== "undefined") ? logService : null
    property bool _closing: false
    property bool _restoringLabel: false
    signal closeRequested()

    function restoreNotificationLabel() {
        var saved = appSettings.eventNotificationLabel || ""
        _restoringLabel = true
        if (!saved) {
            notificationLabelCombo.currentIndex = 0
        } else {
            var idx = notificationLabelCombo.find(saved)
            if (idx >= 0)
                notificationLabelCombo.currentIndex = idx
            else {
                notificationLabelCombo.currentIndex = -1
                notificationLabelCombo.editText = saved
            }
        }
        _restoringLabel = false
    }

    x: mainWindow ? mainWindow.x + (mainWindow.width - width) / 2 : Screen.width / 2 - width / 2
    y: mainWindow ? mainWindow.y + (mainWindow.height - height) / 2 : Screen.height / 2 - height / 2

    function handleClosing() {
        if (_closing)
            return
        _closing = true
        closeRequested()
    }

    onClosing: handleClosing()

    Connections {
        target: frigateRef
        ignoreUnknownSignals: true
        function onLabelsLoaded(labels) {
            _restoringLabel = true
            serverLabels = labels || []
            Qt.callLater(restoreNotificationLabel)
        }
    }

    Component.onCompleted: {
        if (logServiceObj) logServiceObj.refreshLogSize()
        restoreNotificationLabel()
        if (frigateRef && typeof frigateRef.loadLabels === "function")
            frigateRef.loadLabels()
    }

    Timer {
        interval: 2000
        repeat: true
        running: settingsTabs.currentIndex === 1 && logServiceObj !== null
        onTriggered: { if (logServiceObj) logServiceObj.refreshLogSize() }
    }

    Settings {
        id: appSettings
        category: "general"
        property bool restoreLastFullscreen: false
        property bool eventNotificationsEnabled: false
        property real eventNotificationMinScore: 0.5
        property string eventNotificationLabel: ""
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

    Item {
        id: container
        anchors.fill: parent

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

                        CheckRow {
                            checked: appSettings.eventNotificationsEnabled
                            label: "Event notifications"
                            description: "Show a desktop popup for new Frigate events."
                            onToggled: appSettings.eventNotificationsEnabled = !appSettings.eventNotificationsEnabled
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "Label filter"
                                color: NxStyle.text
                                font.pixelSize: 13
                            }
                            ComboBox {
                                id: notificationLabelCombo
                                Layout.fillWidth: true
                                editable: true
                                model: ["Any label"].concat(serverLabels || [])
                                onCurrentTextChanged: {
                                    if (settingsPopup._restoringLabel)
                                        return
                                    appSettings.eventNotificationLabel =
                                        (currentText === "Any label" ? "" : currentText)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "Min score"
                                color: NxStyle.text
                                font.pixelSize: 13
                            }
                            SpinBox {
                                from: 0
                                to: 100
                                value: Math.round(appSettings.eventNotificationMinScore * 100)
                                onValueChanged: appSettings.eventNotificationMinScore = value / 100
                            }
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
