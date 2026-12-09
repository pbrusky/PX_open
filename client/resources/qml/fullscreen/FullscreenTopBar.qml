import QtQuick 2.15
import "qrc:/app/resources/qml/js/CameraUtils.js" as CameraUtils

Item {
    id: root
    height: 36
    width: parent ? parent.width : 0
    z: 30

    property string cameraName: ""
    property bool isPlayback: false
    property bool playbackReady: false
    property bool mainReady: false
    property bool trueMain: false
    property var frigateRef: null
    property bool infoVisible: false
    property string snapshotStatus: ""

    property string codecText: ""
    property string decodeText: ""
    property string resolutionText: ""
    property real fpsValue: 0
    property int bitrateValue: 0

    signal exitRequested()
    signal returnToLiveRequested()
    signal snapshotRequested()

    function refreshInfo() {
        var name = root.cameraName
        if (!root.frigateRef || name === "")
            return
        var codec = (typeof root.frigateRef.cameraCodec === "function")
                    ? (root.frigateRef.cameraCodec(name, true) || "") : ""
        var device = (typeof root.frigateRef.cameraHwDevice === "function")
                     ? (root.frigateRef.cameraHwDevice(name, true) || "") : ""
        root.codecText = CameraUtils.codecDisplayName(codec)
        if (codec === "")
            root.decodeText = "—"
        else if ((typeof root.frigateRef.cameraUsingHw === "function")
                 && root.frigateRef.cameraUsingHw(name, true))
            root.decodeText = device !== "" ? device : "Hardware"
        else
            root.decodeText = "Software"
        root.resolutionText = (typeof root.frigateRef.cameraResolution === "function")
                              ? (root.frigateRef.cameraResolution(name, true) || "") : ""
        root.fpsValue = (typeof root.frigateRef.cameraFps === "function")
                        ? (root.frigateRef.cameraFps(name, true) || 0) : 0
        root.bitrateValue = (typeof root.frigateRef.cameraBitrateKbps === "function")
                            ? (root.frigateRef.cameraBitrateKbps(name, true) || 0) : 0
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.infoVisible
        onTriggered: root.refreshInfo()
    }

    Rectangle {
        anchors.fill: parent
        color: "#00000099"

        Row {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 16

            Text {
                text: root.cameraName
                color: "white"
                font.pixelSize: 15
                font.bold: true
            }
            Text {
                text: {
                    if (!root.isPlayback)
                        return "LIVE"
                    if (!root.playbackReady)
                        return "LOADING..."
                    return "PLAYBACK"
                }
                color: root.isPlayback ? "#FFC107" : "#00C853"
                font.pixelSize: 13
                font.bold: true
            }
            Text {
                text: root.playbackReady ? "" : ((root.mainReady && root.trueMain) ? "MAIN" : "SUB")
                color: (root.mainReady && root.trueMain) ? "#FFC107" : "#90CAF9"
                font.pixelSize: 13
                visible: !root.isPlayback
            }

            Rectangle {
                width: 22
                height: 22
                radius: 3
                color: snapshotArea.containsMouse ? "#404060" : "#00000055"
                border.color: "#666666"
                border.width: 1

                Image {
                    anchors.centerIn: parent
                    width: 14
                    height: 14
                    source: "qrc:/app/assets/icons/nx/cameras.svg"
                    fillMode: Image.PreserveAspectFit
                }

                MouseArea {
                    id: snapshotArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.snapshotRequested()
                }
            }

            Rectangle {
                width: 22
                height: 22
                radius: 3
                color: infoArea.containsMouse ? "#404060" : "#00000055"
                border.color: "#666666"
                border.width: 1
                visible: !root.isPlayback

                Text {
                    anchors.centerIn: parent
                    text: "i"
                    color: "white"
                    font.pixelSize: 13
                    font.bold: true
                }

                MouseArea {
                    id: infoArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.infoVisible = !root.infoVisible
                        if (root.infoVisible)
                            root.refreshInfo()
                    }
                }
            }
        }
    }

    Text {
        anchors.right: parent.right
        anchors.rightMargin: 180
        anchors.verticalCenter: parent.verticalCenter
        text: root.snapshotStatus
        color: "#90CAF9"
        font.pixelSize: 12
        visible: root.snapshotStatus !== ""
        z: 2
    }

    Rectangle {
        width: 70
        height: 28
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.rightMargin: 90
        anchors.topMargin: 10
        radius: 4
        color: root.playbackReady ? "#1B5E20" : "#00000055"
        border.color: root.playbackReady ? "#00C853" : "#444"
        border.width: 1
        z: 1
        visible: root.isPlayback
        Text {
            anchors.centerIn: parent
            text: "Live"
            color: "white"
            font.pixelSize: 13
        }
        MouseArea {
            anchors.fill: parent
            enabled: root.playbackReady
            preventStealing: true
            onClicked: function(mouse) {
                mouse.accepted = true
                root.returnToLiveRequested()
            }
        }
    }

    Rectangle {
        width: 70
        height: 28
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 10
        radius: 4
        color: "#000000AA"
        z: 1
        Text {
            anchors.centerIn: parent
            text: "Exit"
            color: "white"
            font.pixelSize: 13
        }
        MouseArea {
            anchors.fill: parent
            onClicked: function(mouse) {
                mouse.accepted = true
                root.exitRequested()
            }
        }
    }

    Rectangle {
        anchors.top: parent.bottom
        anchors.topMargin: 6
        anchors.left: parent.left
        anchors.leftMargin: 8
        width: 280
        height: infoCol.implicitHeight + 20
        radius: 6
        color: "#000000DD"
        border.color: "#555555"
        border.width: 1
        z: 2
        visible: root.infoVisible

        Column {
            id: infoCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 6

            Text { text: root.cameraName; color: "white"; font.pixelSize: 14; font.bold: true }
            Rectangle { width: parent.width; height: 1; color: "#444444" }

            Row {
                width: parent.width
                Text { width: 80; text: "Codec"; color: "#E0E0E0"; font.pixelSize: 13; style: Text.Outline; styleColor: "#000000" }
                Text { text: root.codecText !== "" ? root.codecText : "—"; color: "white"; font.pixelSize: 12 }
            }
            Row {
                width: parent.width
                Text { width: 80; text: "Decoding"; color: "#E0E0E0"; font.pixelSize: 13; style: Text.Outline; styleColor: "#000000" }
                Text {
                    text: root.decodeText
                    color: root.decodeText === "Software" ? "#FFB74D"
                          : root.decodeText !== "—" ? "#81C784" : "#AAAAAA"
                    font.pixelSize: 12
                }
            }
            Row {
                width: parent.width
                Text { width: 80; text: "Resolution"; color: "#E0E0E0"; font.pixelSize: 13; style: Text.Outline; styleColor: "#000000" }
                Text { text: root.resolutionText !== "" ? root.resolutionText : "—"; color: "white"; font.pixelSize: 12 }
            }
            Row {
                width: parent.width
                Text { width: 80; text: "FPS"; color: "#E0E0E0"; font.pixelSize: 13; style: Text.Outline; styleColor: "#000000" }
                Text { text: root.fpsValue > 0 ? root.fpsValue.toFixed(1) : "—"; color: "white"; font.pixelSize: 12 }
            }
            Row {
                width: parent.width
                Text { width: 80; text: "Bitrate"; color: "#E0E0E0"; font.pixelSize: 13; style: Text.Outline; styleColor: "#000000" }
                Text { text: root.bitrateValue > 0 ? (root.bitrateValue + " kbps") : "—"; color: "white"; font.pixelSize: 12 }
            }
        }
    }
}