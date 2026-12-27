import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import PxOpen 1.0

ApplicationWindow {
    id: healthPopup
    objectName: "CameraHealthPopup"

    width: 720
    height: 520
    minimumWidth: 600
    minimumHeight: 360
    title: "Camera Health"
    color: "#111111"

    property var mainWindow
    property var frigateRef
    property var healthModel: []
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

    function num(v, fallback) {
        return (typeof v === "number" && isFinite(v)) ? v : fallback
    }

    function ageText(age) {
        if (!(age >= 0))
            return "—"
        if (age < 1000)
            return age + " ms"
        return (age / 1000).toFixed(1) + " s"
    }

    function decodeText(name, fullscreen) {
        if (!frigateRef || typeof frigateRef.cameraUsingHw !== "function")
            return "—"
        if (!frigateRef.cameraUsingHw(name, fullscreen))
            return "SW"
        var device = (typeof frigateRef.cameraHwDevice === "function")
                     ? (frigateRef.cameraHwDevice(name, fullscreen) || "") : ""
        return device !== "" ? device : "HW"
    }

    function refresh() {
        var cams = (mainWindow && mainWindow.cameraList && mainWindow.cameraList.length)
                   ? mainWindow.cameraList
                   : ((frigateRef && typeof frigateRef.getCameraList === "function")
                      ? frigateRef.getCameraList() : [])
        var rows = []
        for (var i = 0; i < cams.length; ++i) {
            var c = cams[i]
            var name = "" + (c.name || c.id || "")
            var online = (c.isOnline !== undefined)
                         ? !!c.isOnline
                         : ((frigateRef && typeof frigateRef.isCameraOnline === "function")
                            ? !!frigateRef.isCameraOnline(name) : true)
            var gFps = num(frigateRef && typeof frigateRef.cameraFps === "function"
                           ? frigateRef.cameraFps(name, false) : 0, 0)
            var fFps = num(frigateRef && typeof frigateRef.cameraFps === "function"
                           ? frigateRef.cameraFps(name, true) : 0, 0)
            var gBitrate = num(frigateRef && typeof frigateRef.cameraBitrateKbps === "function"
                               ? frigateRef.cameraBitrateKbps(name, false) : 0, 0)
            var fBitrate = num(frigateRef && typeof frigateRef.cameraBitrateKbps === "function"
                               ? frigateRef.cameraBitrateKbps(name, true) : 0, 0)
            var age = (frigateRef && typeof frigateRef.cameraLastFrameAgeMs === "function")
                      ? num(frigateRef.cameraLastFrameAgeMs(name, false), -1) : -1
            var state = !online ? "Offline"
                        : ((gFps <= 0 && fFps <= 0) ? "No stream"
                           : (age > 3000 ? "Stalled" : "OK"))
            rows.push({
                name: name,
                gridFps: gFps.toFixed(1),
                gridBitrate: gBitrate > 0 ? (gBitrate + " kbps") : "—",
                gridDecode: decodeText(name, false),
                fullFps: fFps.toFixed(1),
                fullBitrate: fBitrate > 0 ? (fBitrate + " kbps") : "—",
                fullDecode: decodeText(name, true),
                lastFrame: ageText(age),
                state: state
            })
        }
        healthModel = rows
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 2000
        repeat: true
        running: healthPopup.visible
        onTriggered: healthPopup.refresh()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Camera Health"
                color: "#FFFFFF"
                font.pixelSize: 20
                font.bold: true
                Layout.fillWidth: true
            }
            Button {
                text: "Refresh"
                onClicked: healthPopup.refresh()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: "#333333"
        }

        Row {
            width: healthList.width
            height: 24
            Rectangle {
                width: 150; height: 24; color: "transparent"
                Text { anchors.left: parent.left; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
                       text: "Camera"; color: "#888888"; font.pixelSize: 11; font.bold: true }
            }
            Rectangle {
                width: 150; height: 24; color: "transparent"
                Text { anchors.centerIn: parent; text: "Grid"; color: "#888888"; font.pixelSize: 11; font.bold: true }
            }
            Rectangle {
                width: 150; height: 24; color: "transparent"
                Text { anchors.centerIn: parent; text: "Fullscreen"; color: "#888888"; font.pixelSize: 11; font.bold: true }
            }
            Rectangle {
                width: 90; height: 24; color: "transparent"
                Text { anchors.centerIn: parent; text: "Last frame"; color: "#888888"; font.pixelSize: 11; font.bold: true }
            }
            Rectangle {
                width: 90; height: 24; color: "transparent"
                Text { anchors.centerIn: parent; text: "Status"; color: "#888888"; font.pixelSize: 11; font.bold: true }
            }
        }

        ListView {
            id: healthList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: healthPopup.healthModel
            delegate: Rectangle {
                width: healthList.width
                height: 40
                color: index % 2 === 0 ? "#181818" : "#141414"

                property var row: modelData

                Row {
                    anchors.fill: parent
                    Rectangle {
                        width: 150; height: 40; color: "transparent"
                        Text { anchors.left: parent.left; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
                               text: row.name; color: "#FFFFFF"; font.pixelSize: 12; elide: Text.ElideRight; width: parent.width - 12 }
                    }
                    Rectangle {
                        width: 150; height: 40; color: "transparent"
                        Column {
                            anchors.centerIn: parent
                            Text { text: row.gridFps + " fps · " + row.gridBitrate; color: "#DDDDDD"; font.pixelSize: 11 }
                            Text { text: row.gridDecode; color: row.gridDecode === "SW" ? "#FFB74D" : "#81C784"; font.pixelSize: 10 }
                        }
                    }
                    Rectangle {
                        width: 150; height: 40; color: "transparent"
                        Column {
                            anchors.centerIn: parent
                            Text { text: row.fullFps + " fps · " + row.fullBitrate; color: "#DDDDDD"; font.pixelSize: 11 }
                            Text { text: row.fullDecode; color: row.fullDecode === "SW" ? "#FFB74D" : "#81C784"; font.pixelSize: 10 }
                        }
                    }
                    Rectangle {
                        width: 90; height: 40; color: "transparent"
                        Text { anchors.centerIn: parent; text: row.lastFrame; color: "#DDDDDD"; font.pixelSize: 11 }
                    }
                    Rectangle {
                        width: 90; height: 40; color: "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: row.state
                            color: row.state === "OK" ? "#81C784"
                                   : row.state === "Stalled" ? "#FFB74D" : "#E57373"
                            font.pixelSize: 11
                            font.bold: true
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Button {
                text: "Close"
                onClicked: healthPopup.closeRequested()
            }
        }
    }
}
