import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import PxOpen 1.0

ApplicationWindow {
    id: aboutWindow
    objectName: "AboutWindow"

    width: 560
    height: Math.max(520, contentCol.implicitHeight + 90)
    minimumWidth: 440
    minimumHeight: 400
    title: "About PX Open"
    color: "#111111"

    property var mainWindow
    property var popupManager
    property bool _closing: false

    signal closeRequested()

    x: mainWindow ? mainWindow.x + (mainWindow.width - width) / 2 : Screen.width / 2 - width / 2
    y: mainWindow ? mainWindow.y + (mainWindow.height - height) / 2 : Screen.height / 2 - height / 2

    function handleClosing() {
        if (_closing)
            return
        _closing = true
        closeRequested()
    }

    onClosing: handleClosing()

    readonly property color labelColor: "#AAAAAA"
    readonly property color valueColor: "#FFFFFF"
    readonly property color mutedColor: "#888888"

    // Reusable label + value row
    component InfoRow: Row {
        property string label: ""
        property string value: ""
        property color valueTextColor: aboutWindow.valueColor
        width: parent ? parent.width : 400
        spacing: 6

        Text {
            text: label
            color: aboutWindow.labelColor
            font.pixelSize: 16
        }
        Text {
            width: parent.width - parent.children[0].width - parent.spacing
            text: value
            color: valueTextColor
            font.pixelSize: 16
            wrapMode: Text.WordWrap
        }
    }

    Column {
        id: contentCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 28
        anchors.bottomMargin: 70
        spacing: 12

        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            source: "qrc:/app/assets/icon.png"
            width: 72
            height: 72
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
        }

        Text {
            width: parent.width
            text: "About PX Open"
            color: "white"
            font.pixelSize: 26
            font.bold: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }

        Rectangle {
            width: parent.width
            height: 1
            color: "#333"
        }

        InfoRow {
            label: "OS:"
            value: AboutInfo.osName
        }

        InfoRow {
            label: "CPU:"
            value: AboutInfo.cpuLoading ? "Loading..." : AboutInfo.cpuName
            valueTextColor: AboutInfo.cpuLoading ? aboutWindow.mutedColor : aboutWindow.valueColor
        }

        InfoRow {
            label: "Memory:"
            value: AboutInfo.memoryLoading ? "Loading..." : AboutInfo.memoryInfo
            valueTextColor: AboutInfo.memoryLoading ? aboutWindow.mutedColor : aboutWindow.valueColor
        }

        Column {
            width: parent.width
            spacing: 4

            Text {
                width: parent.width
                text: "GPUs:"
                color: aboutWindow.labelColor
                font.pixelSize: 16
            }

            Text {
                width: parent.width
                visible: AboutInfo.gpusLoading
                text: "Loading..."
                color: aboutWindow.mutedColor
                font.pixelSize: 16
            }

            Repeater {
                model: AboutInfo.gpusLoading ? [] : AboutInfo.gpuList

                Text {
                    width: parent.width
                    text: "• " + modelData
                    color: aboutWindow.valueColor
                    font.pixelSize: 16
                    wrapMode: Text.WrapAnywhere
                }
            }

            Text {
                width: parent.width
                visible: !AboutInfo.gpusLoading && AboutInfo.gpuList.length === 0
                text: "• Unknown"
                color: aboutWindow.valueColor
                font.pixelSize: 16
            }
        }

        InfoRow {
            label: "Graphics API:"
            value: AboutInfo.graphicsApi
        }

        InfoRow {
            label: "Hardware Decoding:"
            value: "Automatic (software fallback)"
        }

        InfoRow {
            label: "Qt:"
            value: AboutInfo.qtVersion
        }

        InfoRow {
            label: "FFmpeg:"
            value: AboutInfo.ffmpegVersion
        }

        Rectangle {
            width: parent.width
            height: 1
            color: "#333"
        }

        Text {
            width: parent.width
            text: "PX Open Client"
            color: "#BBBBBB"
            font.pixelSize: 16
            wrapMode: Text.WordWrap
        }

        InfoRow {
            label: "Version:"
            value: "" + PX_VERSION
            valueTextColor: "#90CAF9"
        }

        Text {
            width: parent.width
            text: "Frigate Integration"
            color: "#BBBBBB"
            font.pixelSize: 16
            wrapMode: Text.WordWrap
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 20
        spacing: 12

        Button {
            id: shortcutsButton
            text: "Keyboard Shortcuts"

            background: Rectangle {
                color: shortcutsButton.hovered ? "#404060" : "#333333"
                radius: 6
                implicitWidth: 170
                implicitHeight: 36
                border.color: "#666666"
                border.width: 1
            }

            contentItem: Text {
                text: shortcutsButton.text
                color: "white"
                font.pixelSize: 14
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }

            onClicked: {
                if (aboutWindow.popupManager) {
                    aboutWindow.popupManager.openPopup(
                        "qrc:/app/resources/qml/components/popups/ShortcutHelpPopup.qml",
                        {})
                } else {
                    aboutWindow.closeRequested()
                }
            }
        }

        Button {
            id: closeButton
            text: "Close"

            background: Rectangle {
                color: closeButton.hovered ? "#404060" : "#333333"
                radius: 6
                implicitWidth: 100
                implicitHeight: 36
                border.color: "#666666"
                border.width: 1
            }

            contentItem: Text {
                text: closeButton.text
                color: "white"
                font.pixelSize: 14
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }

            onClicked: aboutWindow.closeRequested()
        }
    }
}
