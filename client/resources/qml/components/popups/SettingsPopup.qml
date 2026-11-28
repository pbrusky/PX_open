import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtCore
import PxOpen 1.0

Item {
    id: settingsPopup
    objectName: "SettingsPopup"

    property var mainWindow
    signal closeRequested()

    anchors.fill: parent
    z: 999999

    Settings {
        id: appSettings
        category: "general"
        property bool restoreLastFullscreen: false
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
        width: Math.min(560, settingsPopup.mainWindow ? settingsPopup.mainWindow.width - 40 : 560)
        height: 320
        radius: 8
        color: NxStyle.surfaceAlt
        border.color: NxStyle.borderStrong
        border.width: 1
        anchors.centerIn: parent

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

            // Kiosk mode
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                    radius: 2
                    color: appSettings.restoreLastFullscreen ? NxStyle.accent : NxStyle.surface
                    border.color: appSettings.restoreLastFullscreen ? NxStyle.accentHover : NxStyle.borderStrong
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "✓"
                        color: "white"
                        font.pixelSize: 14
                        font.bold: true
                        visible: appSettings.restoreLastFullscreen
                    }

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.PointingHandCursor
                        onClicked: appSettings.restoreLastFullscreen = !appSettings.restoreLastFullscreen
                    }
                }

                Text {
                    text: "Open last view in fullscreen on startup (Kiosk Mode)"
                    color: NxStyle.text
                    font.pixelSize: 13
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: appSettings.restoreLastFullscreen = !appSettings.restoreLastFullscreen
                    }
                }
            }

            // Disabled placeholders kept from the old settings page
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                opacity: 0.45

                Rectangle {
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                    radius: 2
                    color: NxStyle.surface
                    border.color: NxStyle.borderStrong
                    border.width: 1
                }
                Text {
                    text: "Enable dark mode (not implemented)"
                    color: NxStyle.textMuted
                    font.pixelSize: 13
                    Layout.fillWidth: true
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                opacity: 0.45

                Rectangle {
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                    radius: 2
                    color: NxStyle.surface
                    border.color: NxStyle.borderStrong
                    border.width: 1
                }
                Text {
                    text: "Show notifications (not implemented)"
                    color: NxStyle.textMuted
                    font.pixelSize: 13
                    Layout.fillWidth: true
                }
            }

            Item { Layout.fillHeight: true }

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
