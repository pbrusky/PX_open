import QtQuick 2.15
import QtQuick.Controls 2.15
import PxOpen 1.0
import "qrc:/app/resources/qml/js/CameraUtils.js" as CameraUtils

Item {
    id: overlay
    anchors.fill: parent

    property string cameraName: ""
    property string resolution: ""
    property real fps: 0
    property int bitrateKbps: 0
    property string codec: ""
    property bool usingHw: false
    property bool isOnline: true
    property bool selected: false

    signal infoRequested()
    signal removeRequested()
    signal snapshotRequested()

    property string snapshotStatus: ""

    readonly property color plate: "#000000E6"
    readonly property color plateText: "#F1F3F5"

    // Decoder state comes from the explicit hardware flag, not the codec text.
    readonly property string decodeMode: usingHw ? "HW" : (codec !== "" ? "SW" : "")

    HoverHandler {
        id: hover
    }

    // The cursor can be hidden while idle; don't keep the hover chrome on.
    property bool hovered: hover.hovered && !FullscreenHelper.cursorHidden

    // ------------------------------------------------------------------
    // Motion / event flash
    // ------------------------------------------------------------------
    property bool motionActive: false
    property real _lastFlashMs: 0

    function flashMotion() {
        var now = Date.now()
        if (now - _lastFlashMs < 10000)
            return
        _lastFlashMs = now
        motionActive = true
        flashTimer.restart()
    }

    Timer {
        id: flashTimer
        interval: 1400
        repeat: false
        onTriggered: overlay.motionActive = false
    }

    // Selection / hover / motion border
    Rectangle {
        anchors.fill: parent
        radius: 1
        color: "transparent"
        border.width: (overlay.selected || overlay.hovered || overlay.motionActive) ? 2 : 0
        border.color: overlay.motionActive ? NxStyle.warning : NxStyle.accent
        opacity: (overlay.selected || overlay.hovered || overlay.motionActive) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 120 } }
        z: 5
    }

    // ------------------------------------------------------------------
    // Top-left: camera name on a flat plate, with status dot
    // ------------------------------------------------------------------
    Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 4
        anchors.topMargin: 36
        height: 28
        width: nameRow.implicitWidth + 22
        color: overlay.plate
        border.color: "#00000066"
        border.width: 1
        visible: overlay.cameraName !== ""
        z: 7

        Row {
            id: nameRow
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Rectangle {
                width: 8
                height: 8
                radius: 4
                anchors.verticalCenter: parent.verticalCenter
                color: overlay.isOnline ? NxStyle.online : NxStyle.offline
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: overlay.cameraName
                color: overlay.plateText
                font.pixelSize: 14
                font.bold: true
            }

            // Always-visible decode mode for this camera.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: overlay.decodeMode !== ""
                width: decodeText.implicitWidth + 12
                height: 18
                radius: 2
                color: overlay.decodeMode === "HW" ? "#1E3A2B" : "#3A2E1E"
                border.color: overlay.decodeMode === "HW" ? "#81C784" : "#FFB74D"
                border.width: 1

                Text {
                    id: decodeText
                    anchors.centerIn: parent
                    text: overlay.decodeMode
                    color: overlay.decodeMode === "HW" ? "#81C784" : "#FFB74D"
                    font.pixelSize: 11
                    font.bold: true
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // Top-right: live clock + square hover controls
    // ------------------------------------------------------------------
    Row {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 4
        anchors.rightMargin: 4
        spacing: 6
        z: 10

        Rectangle {
            width: clockText.implicitWidth + 20
            height: 28
            color: overlay.plate
            border.color: "#00000066"
            border.width: 1

            Text {
                id: clockText
                anchors.centerIn: parent
                color: "#D6DAE0"
                font.pixelSize: 13
                text: ""
            }
        }

        Rectangle {
            width: 28
            height: 28
            radius: 1
            color: snapshotArea.containsMouse ? NxStyle.surfaceHover : overlay.plate
            border.color: "#00000066"
            border.width: 1
            opacity: overlay.hovered ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 120 } }

            Image {
                anchors.centerIn: parent
                width: 18
                height: 18
                source: "qrc:/app/assets/icons/nx/cameras.svg"
                fillMode: Image.PreserveAspectFit
            }

            MouseArea {
                id: snapshotArea
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                acceptedButtons: Qt.LeftButton
                onClicked: overlay.snapshotRequested()
            }
        }

        Rectangle {
            width: 28
            height: 28
            radius: 1
            color: infoArea.containsMouse ? NxStyle.surfaceHover : overlay.plate
            border.color: "#00000066"
            border.width: 1
            opacity: overlay.hovered ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 120 } }

            Image {
                anchors.centerIn: parent
                width: 18
                height: 18
                source: "qrc:/app/assets/icons/nx/info.svg"
                fillMode: Image.PreserveAspectFit
            }

            MouseArea {
                id: infoArea
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                acceptedButtons: Qt.LeftButton
                onClicked: overlay.infoRequested()
            }
        }

        Rectangle {
            width: 28
            height: 28
            radius: 1
            color: closeArea.containsMouse ? "#5A1A1A" : overlay.plate
            border.color: "#00000066"
            border.width: 1
            opacity: overlay.hovered ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 120 } }

            Image {
                anchors.centerIn: parent
                width: 18
                height: 18
                source: "qrc:/app/assets/icons/nx/close.svg"
                fillMode: Image.PreserveAspectFit
            }

            MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                acceptedButtons: Qt.LeftButton
                onClicked: overlay.removeRequested()
            }
        }
    }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 6
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6
        text: overlay.snapshotStatus
        color: "#90CAF9"
        font.pixelSize: 11
        z: 12
        visible: overlay.snapshotStatus !== ""
    }

    // ------------------------------------------------------------------
    // Bottom-right: stream stats, only on hover
    // ------------------------------------------------------------------
    Rectangle {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 4
        anchors.bottomMargin: 4
        height: 22
        width: statsText.implicitWidth + 16
        color: overlay.plate
        border.color: "#00000066"
        border.width: 1
        opacity: overlay.hovered && (resolution !== "" || fps > 0) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 120 } }
        z: 7

        Text {
            id: statsText
            anchors.centerIn: parent
            color: "#D6DAE0"
            font.pixelSize: 11
            text: {
                var parts = []
                if (resolution !== "")
                    parts.push(resolution)
                if (fps > 0)
                    parts.push(fps.toFixed(0) + " fps")
                if (bitrateKbps > 0)
                    parts.push(bitrateKbps + " kbps")
                if (codec !== "")
                    parts.push(CameraUtils.codecDisplayName(codec))
                return parts.join("  ·  ")
            }
        }
    }

    Timer {
        id: clockTimer
        interval: 1000
        repeat: true
        running: true
        onTriggered: clockText.text = Qt.formatDateTime(new Date(), "MM/dd hh:mm:ss")
    }

    Component.onCompleted: clockText.text = Qt.formatDateTime(new Date(), "MM/dd hh:mm:ss")
}
