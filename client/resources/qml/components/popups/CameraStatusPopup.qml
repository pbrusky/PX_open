import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import PxOpen 1.0

ApplicationWindow {
    id: statusPopup
    objectName: "CameraStatusPopup"

    width: 560
    height: 520
    title: "Camera Status"
    color: "#111111"

    property var mainWindow
    property var frigateRef
    property var cameraList: []
    property var statusModel: []
    property var onlineState: ({})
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

    function norm(value) {
        return ("" + (value === undefined || value === null ? "" : value)).trim().toLowerCase()
    }

    function isOnlineFor(name, fallback) {
        var key = norm(name)
        var state = statusPopup.onlineState[key]
        return state !== undefined ? !!state : !!fallback
    }

    function decodeLabel(name, fullscreen) {
        if (!frigateRef || typeof frigateRef.cameraUsingHw !== "function")
            return ""
        var hasStats = (typeof frigateRef.cameraCodec === "function")
                       && (frigateRef.cameraCodec(name, fullscreen) || "") !== ""
        if (!hasStats)
            return ""
        if (frigateRef.cameraUsingHw(name, fullscreen)) {
            var device = (typeof frigateRef.cameraHwDevice === "function")
                         ? (frigateRef.cameraHwDevice(name, fullscreen) || "") : ""
            return device !== "" ? device : "Hardware"
        }
        return "Software"
    }

    function refresh() {
        // The QML-side list is updated by MainWindowConnections when streams
        // report online/offline; the C++ getter keeps its initial false value.
        var cams = (mainWindow && mainWindow.cameraList && mainWindow.cameraList.length)
                   ? mainWindow.cameraList
                   : ((frigateRef && typeof frigateRef.getCameraList === "function")
                      ? frigateRef.getCameraList() : (cameraList || []))
        var next = []
        for (var i = 0; i < cams.length; i++) {
            var c = cams[i]
            var name = "" + (c.name || c.id || "")
            var fallback = (c.isOnline !== undefined)
                           ? !!c.isOnline
                           : ((frigateRef && typeof frigateRef.isCameraOnline === "function")
                              ? frigateRef.isCameraOnline(name) : false)
            var online = statusPopup.isOnlineFor(name, fallback)

            next.push({
                name: name,
                online: online,
                deviceGrid: statusPopup.decodeLabel(name, false),
                deviceFull: statusPopup.decodeLabel(name, true)
            })
        }
        statusPopup.statusModel = next
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 1000
        repeat: true
        running: frigateRef !== null && frigateRef !== undefined
        onTriggered: statusPopup.refresh()
    }

    Connections {
        target: frigateRef
        ignoreUnknownSignals: true
        enabled: frigateRef !== null && frigateRef !== undefined
        function onCamerasLoaded(cameras) { statusPopup.refresh() }
        function onCameraStatsChanged(name, resolution, fps, bitrateKbps, codec) { statusPopup.refresh() }
        function onCameraHwDeviceChanged(name, device) { statusPopup.refresh() }
        function onCameraUsingHwChanged(name, usingHw) { statusPopup.refresh() }
        function onCameraOnline(name) {
            var ex = Object.assign({}, statusPopup.onlineState)
            ex[norm(name)] = true
            statusPopup.onlineState = ex
            statusPopup.refresh()
        }
        function onCameraOffline(name) {
            var ex = Object.assign({}, statusPopup.onlineState)
            ex[norm(name)] = false
            statusPopup.onlineState = ex
            statusPopup.refresh()
        }
    }

    Item {
        id: container
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            Text {
                text: "Camera Status"
                color: statusPopup.valueColor
                font.pixelSize: 20
                font.bold: true
                Layout.alignment: Qt.AlignHCenter
            }

            Row {
                spacing: 18
                Layout.alignment: Qt.AlignHCenter

                Rectangle {
                    width: 8
                    height: 8
                    radius: 4
                    color: NxStyle.online
                }
                Text { text: "Online"; color: statusPopup.labelColor; font.pixelSize: 12 }

                Rectangle {
                    width: 8
                    height: 8
                    radius: 4
                    color: NxStyle.offline
                }
                Text { text: "Offline"; color: statusPopup.labelColor; font.pixelSize: 12 }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: "transparent"
                border.color: "#333333"
                border.width: 1
                radius: 4

                Item {
                    id: columnHeader
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 1
                    height: 24

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 30
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Camera"
                        color: statusPopup.mutedColor
                        font.pixelSize: 11
                        font.bold: true
                    }

                    Text {
                        width: 90
                        anchors.right: fullHeader.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Grid"
                        color: statusPopup.mutedColor
                        font.pixelSize: 11
                        font.bold: true
                        horizontalAlignment: Text.AlignRight
                    }

                    Text {
                        id: fullHeader
                        width: 100
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Fullscreen"
                        color: statusPopup.mutedColor
                        font.pixelSize: 11
                        font.bold: true
                        horizontalAlignment: Text.AlignRight
                    }
                }

                ListView {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: columnHeader.bottom
                    anchors.bottom: parent.bottom
                    anchors.margins: 1
                    clip: true
                    model: statusPopup.statusModel

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                        contentItem: Rectangle {
                            implicitWidth: 4
                            radius: 2
                            color: "#555555"
                        }
                    }

                    delegate: Rectangle {
                        width: ListView.view.width
                        height: 36
                        color: index % 2 === 0 ? "#181818" : "#141414"

                        Rectangle {
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: 8
                            height: 8
                            radius: 4
                            color: modelData.online ? NxStyle.online : NxStyle.offline
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 30
                            anchors.right: gridText.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.name
                            color: statusPopup.valueColor
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }

                        Text {
                            id: gridText
                            width: 90
                            anchors.right: fullText.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.deviceGrid !== "" ? modelData.deviceGrid : "—"
                            color: modelData.deviceGrid === "Software" ? "#FFB74D"
                                   : modelData.deviceGrid !== "" ? "#81C784"
                                   : statusPopup.mutedColor
                            font.pixelSize: 12
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                        }

                        Text {
                            id: fullText
                            width: 100
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.deviceFull !== "" ? modelData.deviceFull : "—"
                            color: modelData.deviceFull === "Software" ? "#FFB74D"
                                   : modelData.deviceFull !== "" ? "#81C784"
                                   : statusPopup.mutedColor
                            font.pixelSize: 12
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            Row {
                Layout.alignment: Qt.AlignHCenter
                Button {
                    text: "Close"
                    onClicked: statusPopup.closeRequested()
                }
            }
        }
    }
}
