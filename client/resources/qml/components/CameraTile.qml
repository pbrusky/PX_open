import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Dialogs
import PxOpen 1.0
import "qrc:/app/resources/qml/js/CameraUtils.js" as CameraUtils

Item {
    id: tile
    z: dragging ? 99999 : 0

    property bool dragging: false
    property int tileIndex: -1

    property var mainWindow
    property var gridRoot
    property var frigateRef

    property string cameraName: ""

    property string resolution: ""
    property real fps: 0
    property int bitrateKbps: 0
    property string codec: ""
    property string hwDevice: ""
    property bool usingHw: false
    property string streamType: ""
    property bool infoPanelVisible: false

    property var frameQueue: null
    property string boundCameraName: ""

    property real originalX: 0
    property real originalY: 0

    // Main-stream snapshot state
    property string snapshotPath: ""
    property var mainSnapshotQueue: null
    property int snapshotWaitTicks: 0

    property bool isOnline: cameraName !== "" && frameQueue !== null

    signal removeRequested()

    function codecLabel() {
        if (codec === "")
            return "—"
        return CameraUtils.codecDisplayName(codec)
    }

    function decodeLabel() {
        if (usingHw)
            return hwDevice !== "" ? hwDevice : "Hardware"
        if (codec !== "")
            return "Software"
        return "—"
    }

    function bindQueue() {
        if (tile.frigateRef &&
            tile.cameraName !== "" &&
            typeof tile.frigateRef.getQueue === "function") {

            if (tile.boundCameraName !== tile.cameraName || tile.frameQueue === null) {
                tile.boundCameraName = tile.cameraName
                tile.frameQueue = tile.frigateRef.getQueue(tile.cameraName)
            }
            pullStats()
        } else {
            tile.boundCameraName = ""
            tile.frameQueue = null
            tile.resolution = ""
            tile.fps = 0
            tile.bitrateKbps = 0
            tile.codec = ""
            tile.hwDevice = ""
            tile.usingHw = false
        }
    }

    function pullStats() {
        if (!frigateRef || cameraName === "")
            return
        try {
            if (typeof frigateRef.cameraResolution === "function")
                resolution = frigateRef.cameraResolution(cameraName) || ""
            if (typeof frigateRef.cameraFps === "function")
                fps = frigateRef.cameraFps(cameraName) || 0
            if (typeof frigateRef.cameraBitrateKbps === "function")
                bitrateKbps = frigateRef.cameraBitrateKbps(cameraName) || 0
            if (typeof frigateRef.cameraCodec === "function")
                codec = frigateRef.cameraCodec(cameraName) || ""
            if (typeof frigateRef.cameraHwDevice === "function")
                hwDevice = frigateRef.cameraHwDevice(cameraName) || ""
            if (typeof frigateRef.cameraUsingHw === "function")
                usingHw = !!frigateRef.cameraUsingHw(cameraName)
        } catch (e) {}
    }

    Connections {
        target: frigateRef
        ignoreUnknownSignals: true
        function onCameraStatsChanged(name, res, f, br, c) {
            if (name !== cameraName)
                return
            resolution = res || ""
            fps = f || 0
            bitrateKbps = br || 0
            codec = c || ""
        }
        function onCameraHwDeviceChanged(name, device) {
            if (name === cameraName)
                hwDevice = device || ""
        }
        function onCameraUsingHwChanged(name, hw) {
            if (name === cameraName)
                usingHw = !!hw
        }
        function onMotionActivityLoaded(camId, points) {
            if (camId === cameraName && points && points.length)
                tileOverlay.flashMotion()
        }
        function onEventsLoaded(camId, list) {
            if (camId === cameraName && list && list.length)
                tileOverlay.flashMotion()
        }
    }

    Timer {
        interval: 1000
        running: cameraName !== ""
        repeat: true
        onTriggered: pullStats()
    }

    onCameraNameChanged: { tile.infoPanelVisible = false; bindQueue() }
    Component.onCompleted: bindQueue()

    onVisibleChanged: {
        if (visible && cameraName !== "")
            bindQueue()
    }

    Rectangle {
        anchors.fill: parent
        color: NxStyle.background
        radius: NxStyle.radius
        visible: frameQueue === null
    }

    // Hidden item used only to grab a frame from the main-stream queue.
    CameraVideoItem {
        id: mainSnapshotVideo
        visible: false
    }

    CameraVideoItem {
        id: tileVideo
        anchors.fill: parent
        queue: frameQueue
        visible: frameQueue !== null

        onHardwareFrameTransferFailed: {
            if (frigateRef && typeof frigateRef.disableHardwareForCamera === "function")
                frigateRef.disableHardwareForCamera(tile.cameraName)
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000AA"
        visible: cameraName !== "" && frameQueue === null
        z: 50
        Text {
            anchors.centerIn: parent
            text: "Connecting…"
            color: "#aaaaaa"
            font.pixelSize: 13
        }
    }

    // Drag layer — BELOW overlay
    MouseArea {
        id: dragArea
        anchors.fill: parent
        z: 100
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: false
        propagateComposedEvents: true

        drag.target: tile
        drag.axis: Drag.XAndYAxis
        drag.threshold: 8

        onPressed: function(mouse) {
            if (mouse.button !== Qt.LeftButton)
                return
            originalX = tile.x
            originalY = tile.y
            tile.anchors.centerIn = undefined
            tile.z = 99999
            if (tile.parent)
                tile.parent.z = 99999
        }

        onPositionChanged: function(mouse) {
            if (!dragArea.drag.active)
                return
            dragging = true
            tile.z = 99999
            if (tile.parent)
                tile.parent.z = 99999
            if (gridRoot && gridRoot.updateHoverIndex) {
                var g = tile.mapToItem(gridRoot, tile.width / 2, tile.height / 2)
                gridRoot.updateHoverIndex(g.x, g.y, cameraName)
            }
        }

        onReleased: function(mouse) {
            var didDrag = dragging || dragArea.drag.active
            var fromIndex = tile.tileIndex

            if (didDrag && gridRoot && gridRoot.updateHoverIndex) {
                var g = tile.mapToItem(gridRoot, tile.width / 2, tile.height / 2)
                gridRoot.updateHoverIndex(g.x, g.y, cameraName)
            }

            dragging = false
            tile.z = 0
            if (tile.parent)
                tile.parent.z = 0

            if (didDrag && fromIndex >= 0 && mainWindow && mainWindow.dropHandler)
                mainWindow.dropHandler.reorderTile(fromIndex, tile)

            tile.x = originalX
            tile.y = originalY
            tile.anchors.centerIn = tile.parent

            if (gridRoot)
                gridRoot.hoverIndex = -1
        }

        onDoubleClicked: function(mouse) {
            if (gridRoot && gridRoot.enterFullscreen && cameraName !== "")
                gridRoot.enterFullscreen(cameraName)
        }

        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
                contextMenu.open()
                return
            }
            // Select camera for grid timeline / events panel
            if (cameraName !== "" && mainWindow)
                mainWindow.selectedCameraId = cameraName
        }
    }

    // Overlay ABOVE drag — i / x get clicks
    CameraTileOverlay {
        id: tileOverlay
        anchors.fill: parent
        z: 300
        visible: cameraName !== ""
        cameraName: tile.cameraName
        resolution: tile.resolution
        fps: tile.fps
        bitrateKbps: tile.bitrateKbps
        codec: tile.codec
        usingHw: tile.usingHw
        isOnline: tile.isOnline
        selected: mainWindow && mainWindow.selectedCameraId === tile.cameraName
        onInfoRequested: {
            tile.infoPanelVisible = !tile.infoPanelVisible
        }
        onRemoveRequested: {
            tile.handleRemove()
        }
        onSnapshotRequested: {
            var cam = (tile.cameraName !== "" ? tile.cameraName : "camera")
                      .toString().replace(/[^\w\-]+/g, "_")
            snapshotDialog.selectedFile = "file:///" + cam + "_"
                                          + Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss")
                                          + ".jpg"
            snapshotDialog.open()
        }
    }

    FileDialog {
        id: snapshotDialog
        title: "Save camera snapshot"
        fileMode: FileDialog.SaveFile
        nameFilters: ["JPEG image (*.jpg)"]
        defaultSuffix: "jpg"
        onAccepted: {
            var path = selectedFile.toString()
            if (path.indexOf("file:///") === 0)
                path = path.substring(8)
            else if (path.indexOf("file://") === 0)
                path = path.substring(7)
            snapshotPath = decodeURIComponent(path)

            tileOverlay.snapshotStatus = "Opening main stream…"
            snapshotStatusTimer.restart()
            mainSnapshotQueue = (frigateRef && typeof frigateRef.getFullscreenQueue === "function")
                                ? frigateRef.getFullscreenQueue(tile.cameraName) : null
            mainSnapshotVideo.queue = mainSnapshotQueue
            snapshotWaitTicks = 0
            mainSnapshotWaitTimer.restart()
        }
    }

    Timer {
        id: mainSnapshotWaitTimer
        interval: 120
        repeat: true
        onTriggered: {
            snapshotWaitTicks++
            var ready = mainSnapshotQueue
                        && typeof mainSnapshotQueue.hasFrames === "function"
                        && mainSnapshotQueue.hasFrames()
            if (ready) {
                stop()
                var ok = mainSnapshotVideo.saveSnapshot(snapshotPath)
                tileOverlay.snapshotStatus = ok ? "Saved" : "Save failed"
                snapshotStatusTimer.restart()
            } else if (snapshotWaitTicks >= 80) {
                stop()
                tileOverlay.snapshotStatus = "Main stream timed out"
                snapshotStatusTimer.restart()
            } else {
                return
            }
            mainSnapshotVideo.queue = null
            mainSnapshotQueue = null
            if (frigateRef && typeof frigateRef.stopFullscreenStream === "function")
                frigateRef.stopFullscreenStream(tile.cameraName)
        }
    }

    Timer {
        id: snapshotStatusTimer
        interval: 2000
        onTriggered: tileOverlay.snapshotStatus = ""
    }

    Rectangle {
        id: infoPanel
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        anchors.left: parent.left
        anchors.leftMargin: 4
        width: Math.min(140, parent.width - 8)
        height: infoCol.implicitHeight + 16
        radius: 6
        color: "#FC000000"
        border.color: "#777777"
        border.width: 1
        z: 400
        visible: tile.infoPanelVisible

        Column {
            id: infoCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 8
            spacing: 5

            Text { text: tile.cameraName; color: "white"; font.pixelSize: 14; font.bold: true }
            Rectangle { width: parent.width; height: 1; color: "#444444" }

            Row {
                width: parent.width
                Text { width: 54; text: "Codec"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text { width: parent.width - 54; text: tile.codecLabel(); color: "white"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
            }
            Row {
                width: parent.width
                Text { width: 54; text: "Decoding"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text {
                    width: parent.width - 54
                    text: tile.decodeLabel()
                    color: tile.decodeLabel() === "Software" ? "#FFB74D"
                          : tile.decodeLabel() !== "—" ? "#81C784" : "#AAAAAA"
                    font.pixelSize: 11
                    font.bold: true
                    elide: Text.ElideRight
                }
            }
            Row {
                width: parent.width
                Text { width: 54; text: "Resolution"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text { width: parent.width - 54; text: tile.resolution !== "" ? tile.resolution : "—"; color: "white"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
            }
            Row {
                width: parent.width
                Text { width: 54; text: "FPS"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text { width: parent.width - 54; text: tile.fps > 0 ? tile.fps.toFixed(1) : "—"; color: "white"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
            }
            Row {
                width: parent.width
                Text { width: 54; text: "Bitrate"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text { width: parent.width - 54; text: tile.bitrateKbps > 0 ? (tile.bitrateKbps + " kbps") : "—"; color: "white"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
            }
        }
    }

    Menu {
        id: contextMenu
        title: cameraName !== "" ? cameraName : "Camera"
        MenuItem {
            text: "Fullscreen"
            enabled: cameraName !== ""
            onTriggered: {
                if (gridRoot && gridRoot.enterFullscreen)
                    gridRoot.enterFullscreen(cameraName)
            }
        }
        MenuItem {
            text: "Camera info"
            enabled: cameraName !== ""
            onTriggered: tile.infoPanelVisible = !tile.infoPanelVisible
        }
        MenuItem {
            text: "Remove Camera"
            enabled: cameraName !== ""
            onTriggered: tile.handleRemove()
        }
    }

    function handleRemove() {
        if (frigateRef && cameraName !== "" &&
            typeof frigateRef.stopStream === "function")
            frigateRef.stopStream(cameraName)
        if (gridRoot && gridRoot.removeTile)
            gridRoot.removeTile(tileIndex)
    }
}