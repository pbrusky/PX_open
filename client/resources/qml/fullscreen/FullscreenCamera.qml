import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Dialogs
import PxOpen 1.0

Item {
    id: root
    anchors.fill: parent
    visible: false
    z: 100000

    property string cameraId: ""
    property string cameraName: ""
    property var frigateRef: null
    property var subQueue: null
    property var mainQueue: null
    property var playbackQueue: null
    property bool isOnline: false
    property bool closeEnabled: false

    property alias mainReady: liveLayers.mainReady
    property bool trueMain: false

    property bool isPlayback: false
    property bool playbackReady: false
    property real _lastSeekTs: -1
    property double _lastSeekWall: 0
    property int loadSecs: 0
    property bool timelinePointerInside: false
    property bool _returningLive: false
    property int _seekGen: 0
    property int _activeSeekGen: -1
    property bool seekArmed: false
    property real pendingSeekMs: -1

    signal requestClose()

    onSubQueueChanged: liveLayers.subQueue = subQueue
    onMainQueueChanged: liveLayers.mainQueue = mainQueue
    onFrigateRefChanged: {
        liveLayers.frigateRef = frigateRef
        apiConn.target = frigateRef
        // The timeline uses its own copy for skip/pause/speed; keep it fresh
        // if the backend object is replaced (e.g. after reconnecting).
        if (timelineLoader.item)
            timelineLoader.item.frigateRef = frigateRef
    }
    onCameraNameChanged: liveLayers.cameraName = cameraName
    onCameraIdChanged: liveLayers.cameraId = cameraId
    onIsPlaybackChanged: {
        liveLayers.isPlayback = isPlayback
        if (timelineLoader.item)
            timelineLoader.item.isPlayback = isPlayback
    }
    onPlaybackReadyChanged: liveLayers.playbackReady = playbackReady

    onPlaybackQueueChanged: {
        playbackQueueConn.target = playbackQueue
        playbackVideo.queue = playbackQueue
        if (isPlayback && playbackQueue && !playbackReady
                && root._activeSeekGen >= 0
                && root._activeSeekGen === root._seekGen)
            forcePlaybackTimer.restart()
    }

    function timelineExportUiOpen() {
        if (!timelineLoader.item)
            return false
        if (timelineLoader.item.exportUiOpen)
            return true
        if (timelineLoader.item.exportBusy)
            return true
        if (timelineLoader.item.exportConfirm && timelineLoader.item.exportConfirm.item && timelineLoader.item.exportConfirm.item.visible)
            return true
        if (timelineLoader.item.exportEndMs > timelineLoader.item.exportStartMs)
            return true
        return false
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        z: -1
    }

    LiveFullscreenLayers {
        id: liveLayers
        anchors.fill: parent
        z: 0
        cameraId: root.cameraId
        cameraName: root.cameraName
        frigateRef: root.frigateRef
        subQueue: root.subQueue
        mainQueue: root.mainQueue
        isPlayback: root.isPlayback
        playbackReady: root.playbackReady
        visible: !root.playbackReady
        opacity: root.playbackReady ? 0 : 1
    }

    CameraVideoItem {
        id: playbackVideo
        anchors.fill: parent
        z: 2
        opacity: root.playbackReady ? 1.0 : 0.0
        queue: root.playbackQueue

        onHardwareFrameTransferFailed: {
            if (frigateRef && typeof frigateRef.disableHardwareForCamera === "function") {
                var id = root.cameraId !== "" ? root.cameraId : root.cameraName
                frigateRef.disableHardwareForCamera(id)
            }
        }

        onFramePresented: {
            // Re-seeks keep root.playbackReady true, so do not gate on it —
            // markPlaybackReady() also restarts the timeline clock.
            // The playhead is driven by decoder PTS signals, not by frames
            // arriving here, so no wall-time advancement is done.
            if (root.isPlayback)
                root.markPlaybackReady()
        }
        onHasFrameChanged: {
            if (hasFrame && root.isPlayback)
                root.markPlaybackReady()
        }
    }

    // Show the actual recorded frame while the video range is being prepared.
    Image {
        id: playbackSnapshot
        anchors.fill: parent
        z: 3
        fillMode: Image.PreserveAspectFit
        cache: false
        visible: root.isPlayback && !root.playbackReady && source.toString().length > 0
    }

    Connections {
        id: playbackQueueConn
        target: root.playbackQueue
        ignoreUnknownSignals: true
        function onFrameReady() {
            if (root.isPlayback)
                root.markPlaybackReady()
        }
    }

    FullscreenLoadingOverlay {
        active: root.isPlayback && !root.playbackReady
        loadSecs: root.loadSecs
    }

    Timer {
        interval: 1000
        running: root.isPlayback && !root.playbackReady
        repeat: true
        onTriggered: root.loadSecs++
    }

    Connections {
        id: apiConn
        target: root.frigateRef
        ignoreUnknownSignals: true

        function onRecordingsLoaded(id, segments) {
            if (id !== root.cameraId && id !== root.cameraName)
                return
            applyRecordings(segments)
        }

        function onMotionActivityLoaded(id, points) {
            if (id !== root.cameraId && id !== root.cameraName)
                return
            applyMotion(points)
        }

        function onPlaybackStarted(id) {
            if (id !== root.cameraId && id !== root.cameraName)
                return
            root.isPlayback = true
            root._activeSeekGen = root._seekGen
            forcePlaybackTimer.ticks = 0
            forcePlaybackTimer.restart()
        }

        function onPlaybackStopped(id) {
            if (id !== root.cameraId && id !== root.cameraName)
                return
            if (root._returningLive)
                return
            if (root.isPlayback && root.playbackReady) {
                root.returnToLive()
                return
            }
            if (root.isPlayback && !root.playbackReady) {
                root.isPlayback = false
                root.playbackReady = false
                root.loadSecs = 0
                root._activeSeekGen = -1
                forcePlaybackTimer.stop()
                playbackVideo.queue = null
                root.playbackQueue = null
                playbackQueueConn.target = null
            }
        }

        function onFullscreenMainStatus(name, isTrueMain) {
            if (name === root.cameraId || name === root.cameraName)
                root.trueMain = isTrueMain
        }
    }

    Timer {
        id: forcePlaybackTimer
        interval: 100
        repeat: true
        running: false
        property int ticks: 0
        onTriggered: {
            ticks++
            if (!root.isPlayback) {
                stop()
                return
            }
            if (root._activeSeekGen < 0 || root._seekGen !== root._activeSeekGen)
                return

            if (playbackVideo.hasFrame) {
                root.markPlaybackReady()
                stop()
                return
            }
            if (root.playbackQueue
                    && typeof root.playbackQueue.hasReceivedFrames === "function"
                    && root.playbackQueue.hasReceivedFrames()) {
                root.markPlaybackReady()
                stop()
                return
            }
            if (root.playbackQueue
                    && typeof root.playbackQueue.hasFrames === "function"
                    && root.playbackQueue.hasFrames()) {
                root.markPlaybackReady()
                stop()
                return
            }
            // VOD segments can be slow to prepare on remote hosts; allow
            // enough time for the first clip to download before giving up.
            if (ticks > 1200) {
                stop()
                root.isPlayback = false
                root.playbackReady = false
                root.loadSecs = 0
                root._activeSeekGen = -1
                playbackVideo.queue = null
                root.playbackQueue = null
                if (frigateRef && typeof frigateRef.switchToLive === "function") {
                    var id = root.cameraId !== "" ? root.cameraId : root.cameraName
                    frigateRef.switchToLive(id)
                }
            }
        }
    }

    Timer {
        id: closeArmTimer
        interval: 400
        onTriggered: root.closeEnabled = true
    }

    Timer {
        id: seekArmTimer
        interval: 600
        repeat: false
        onTriggered: root.seekArmed = true
    }

    Timer {
        id: timelineHideTimer
        interval: 1800
        onTriggered: {
            if (!timelineLoader.item)
                return
            if (root.timelinePointerInside || bottomEdge.containsMouse)
                return
            if (timelineLoader.item.calendarOpen)
                return
            if (root.timelineExportUiOpen())
                return
            if (typeof timelineLoader.item.hideTimeline === "function")
                timelineLoader.item.hideTimeline()
            else
                timelineLoader.item.collapsed = true
        }
    }

    Timer {
        id: recordingsPollTimer
        interval: 400
        repeat: true
        running: false
        property int tries: 0
        onTriggered: {
            tries++
            var id = root.cameraId !== "" ? root.cameraId : root.cameraName
            if (frigateRef && typeof frigateRef.getRecordingsForCamera === "function") {
                var segs = frigateRef.getRecordingsForCamera(id)
                if (segs && segs.length > 0) {
                    applyRecordings(segs)
                    stop()
                    return
                }
            }
            if (tries >= 20)
                stop()
        }
    }

    FocusScope {
        anchors.fill: parent
        focus: true
        z: 20
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_F && root.closeEnabled) {
                root.tryExit()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_L) {
                root.returnToLive()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                if (!frigateRef)
                    return
                // The backend's currentPosition() only tracks the last seek.
                // Use the moving playhead when in playback, else live time.
                var pos = timelineLoader.item ? timelineLoader.item.playbackPositionMs : 0
                if (pos <= 0)
                    pos = Date.now()
                var target = pos + (event.key === Qt.Key_Left ? -10 : 10) * 1000
                if (target < 0)
                    target = 0
                root.seekArmed = true
                root.onTimelineSeek(target)
                event.accepted = true
            }
        }
        Keys.onReleased: function(event) {
            if (event.key === Qt.Key_Escape && root.closeEnabled) {
                root.tryExit()
                event.accepted = true
            }
        }
    }

    MouseArea {
        id: videoClickArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.bottomMargin: timelineLoader.height > 0 ? timelineLoader.height : 0
        z: 25
        acceptedButtons: Qt.LeftButton
        propagateComposedEvents: false
        onDoubleClicked: function(mouse) {
            mouse.accepted = true
            root.tryExit()
        }
    }

    FullscreenTopBar {
        id: fullscreenTopBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        cameraName: root.cameraName
        frigateRef: root.frigateRef
        isPlayback: root.isPlayback
        playbackReady: root.playbackReady
        mainReady: liveLayers.mainReady
        trueMain: root.trueMain
        onExitRequested: root.tryExit()
        onReturnToLiveRequested: root.returnToLive()
        onSnapshotRequested: root.requestSnapshot()
    }

    function requestSnapshot() {
        var cam = (root.cameraName !== "" ? root.cameraName : root.cameraId)
                  .toString().replace(/[^\w\-]+/g, "_")
        snapshotDialog.selectedFile = "file:///" + cam + "_"
                                      + Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss")
                                      + ".jpg"
        snapshotDialog.open()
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
            path = decodeURIComponent(path)

            var target = root.isPlayback ? playbackVideo : liveLayers.mainVideo
            var ok = (target && typeof target.saveSnapshot === "function")
                     ? target.saveSnapshot(path) : false
            fullscreenTopBar.snapshotStatus = ok ? "Saved" : "Save failed"
            snapshotStatusTimer.restart()
        }
    }

    Timer {
        id: snapshotStatusTimer
        interval: 2000
        onTriggered: fullscreenTopBar.snapshotStatus = ""
    }

    // Camera info panel — anchored to the lower-left of the fullscreen view,
    // just above the timeline. Kept here (not in FullscreenTopBar) so it can
    // anchor to the camera window.
    Rectangle {
        anchors.bottom: timelineLoader.top
        anchors.bottomMargin: 12
        anchors.left: parent.left
        anchors.leftMargin: 12
        width: 140
        height: infoCol.implicitHeight + 16
        radius: 6
        color: "#FC000000"
        border.color: "#777777"
        border.width: 1
        z: 90
        visible: fullscreenTopBar.infoVisible

        Column {
            id: infoCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 8
            spacing: 5

            Text { text: fullscreenTopBar.cameraName; color: "white"; font.pixelSize: 14; font.bold: true }
            Rectangle { width: parent.width; height: 1; color: "#555555" }

            Row {
                width: parent.width
                Text { width: 54; text: "Codec"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text { width: parent.width - 54; text: fullscreenTopBar.codecText !== "" ? fullscreenTopBar.codecText : "—"; color: "white"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
            }
            Row {
                width: parent.width
                Text { width: 54; text: "Decoding"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text {
                    width: parent.width - 54
                    text: fullscreenTopBar.decodeText
                    color: fullscreenTopBar.decodeText === "Software" ? "#FFB74D"
                          : fullscreenTopBar.decodeText !== "—" ? "#81C784" : "#AAAAAA"
                    font.pixelSize: 11
                    font.bold: true
                    elide: Text.ElideRight
                }
            }
            Row {
                width: parent.width
                Text { width: 54; text: "Resolution"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text { width: parent.width - 54; text: fullscreenTopBar.resolutionText !== "" ? fullscreenTopBar.resolutionText : "—"; color: "white"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
            }
            Row {
                width: parent.width
                Text { width: 54; text: "FPS"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text { width: parent.width - 54; text: fullscreenTopBar.fpsValue > 0 ? fullscreenTopBar.fpsValue.toFixed(1) : "—"; color: "white"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
            }
            Row {
                width: parent.width
                Text { width: 54; text: "Bitrate"; color: "#9AA0A6"; font.pixelSize: 10 }
                Text { width: parent.width - 54; text: fullscreenTopBar.bitrateValue > 0 ? (fullscreenTopBar.bitrateValue + " kbps") : "—"; color: "white"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
            }
        }
    }

    Loader {
        id: timelineLoader
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        z: 40
        height: item ? Math.max(item.height, 0) : 0
        source: "qrc:/app/resources/qml/fullscreen/FullscreenTimeline.qml"
        active: true
        onLoaded: {
            applyTimelineCamera()
            if (item) {
                try { item.seekRequested.disconnect(root.onTimelineSeek) } catch (e) {}
                item.seekRequested.connect(root.onTimelineSeek)
                try { item.hoverActiveChanged.disconnect(root.onTimelineHoverActive) } catch (e2) {}
                if (item.hoverActiveChanged)
                    item.hoverActiveChanged.connect(root.onTimelineHoverActive)
            }
        }
    }

    MouseArea {
        id: bottomEdge
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        // Keep the hit area active while the timeline is expanded; its z is
        // below the timeline, so it does not block the timeline controls.
        height: 56
        z: 36
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        visible: height > 0
        onEntered: {
            showTimelineBar()
            timelineHideTimer.stop()
        }
        onExited: {
            if (root.timelineExportUiOpen())
                return
            if (!root.timelinePointerInside)
                timelineHideTimer.restart()
        }
        onPositionChanged: {
            showTimelineBar()
            timelineHideTimer.stop()
        }
    }

    function onTimelineHoverActive(active) {
        root.timelinePointerInside = active
        var keep = active
                || (timelineLoader.item && timelineLoader.item.calendarOpen)
                || root.timelineExportUiOpen()
        if (keep) {
            timelineHideTimer.stop()
            if (active || root.timelineExportUiOpen())
                showTimelineBar()
        } else {
            timelineHideTimer.restart()
        }
    }

    // The backend's currentPosition() only tracks the last seek. QML advances
    // playbackPositionMs locally, so expose that as the real current position.
    function currentPlaybackPosition() {
        return timelineLoader.item ? timelineLoader.item.playbackPositionMs : 0
    }

    function markPlaybackReady() {
        if (root._activeSeekGen < 0 || root._seekGen !== root._activeSeekGen)
            return
        if (root.playbackReady)
            return

        root.playbackReady = true
        root.loadSecs = 0
        playbackSnapshot.source = ""
        forcePlaybackTimer.stop()

        var id = root.cameraId !== "" ? root.cameraId : root.cameraName
        if (typeof liveLayers.pauseMainForPlayback === "function")
            liveLayers.pauseMainForPlayback()
        root.mainQueue = null
        if (frigateRef && typeof frigateRef.stopFullscreenStream === "function") {
            Qt.callLater(function() {
                if (frigateRef && typeof frigateRef.stopFullscreenStream === "function")
                    frigateRef.stopFullscreenStream(id)
            })
        }
        if (!root.timelinePointerInside)
            timelineHideTimer.restart()
    }

    function tryExit() {
        root.requestClose()
    }

    function showTimelineBar() {
        if (!timelineLoader.item)
            return
        timelineLoader.item.allowAutoReveal = true
        timelineLoader.item.collapsed = false
        timelineHideTimer.stop()
    }

    function applyTimelineCamera() {
        if (!timelineLoader.item)
            return
        var id = root.cameraId !== "" ? root.cameraId : root.cameraName
        timelineLoader.item.recordings = []
        timelineLoader.item.events = []
        timelineLoader.item.motionPoints = []
        if (timelineLoader.item.recordingDays !== undefined) timelineLoader.item.recordingDays = []
        timelineLoader.item.startTs = 0
        timelineLoader.item.endTs = 0
        timelineLoader.item.dataStartTs = 0
        timelineLoader.item.dataEndTs = 0
        timelineLoader.item.viewStartTs = 0
        timelineLoader.item.viewEndTs = 0
        timelineLoader.item._viewLock = false
        timelineLoader.item._fixedDayMode = false
        timelineLoader.item.hoverTsMs = -1
        if (!root.isPlayback)
            timelineLoader.item.playbackPositionMs = 0
        timelineLoader.item.cameraId = id
        timelineLoader.item.cameraName = root.cameraName
        timelineLoader.item.frigateRef = root.frigateRef
        timelineLoader.item.allowAutoReveal = true
        timelineLoader.item.collapsed = false
        timelineLoader.item.isPlayback = root.isPlayback
        timelineLoader.item.followLive = !root.isPlayback
        root.timelinePointerInside = false
        if (timelineLoader.item) {
            timelineLoader.item.exportBusy = false
            timelineLoader.item.exportStartMs = -1
            timelineLoader.item.exportEndMs = -1
            timelineLoader.item.exportUiOpen = false
            if (typeof timelineLoader.item.clearExportRange === "function")
                timelineLoader.item.clearExportRange()
            if (timelineLoader.item.exportConfirm && timelineLoader.item.exportConfirm.item) {
                timelineLoader.item.exportConfirm.item.visible = false
                if (typeof timelineLoader.item.exportConfirm.item.close === "function")
                    timelineLoader.item.exportConfirm.item.close()
            }
            if (timelineLoader.item.exportConfirm)
                timelineLoader.item.exportConfirm.active = false
            Qt.callLater(function() {
                if (!timelineLoader.item)
                    return
                timelineLoader.item.refreshExportUiOpen()
                timelineHideTimer.restart()
            })
        }
    }

    function applyRecordings(segments) {
        if (!timelineLoader.item)
            return
        timelineLoader.item.recordings = segments
        if (segments && segments.length > 0) {
            timelineLoader.item.startTs = Number(segments[0].start)
            timelineLoader.item.endTs = Number(segments[segments.length - 1].end)
            if (typeof timelineLoader.item.setDataRange === "function")
                timelineLoader.item.setDataRange(timelineLoader.item.startTs, timelineLoader.item.endTs)
        }
    }

    function applyMotion(points) {
        if (!timelineLoader.item)
            return
        if (typeof timelineLoader.item.applyMotionPoints === "function")
            timelineLoader.item.applyMotionPoints(points || [])
        else
            timelineLoader.item.motionPoints = points || []
    }

    function applyEvents(list) {
        if (!timelineLoader.item)
            return
        timelineLoader.item.events = list || []
    }

    function onTimelineSeek(tsMs) {
        if (!frigateRef)
            return
        if (!root.seekArmed)
            return
        if (tsMs <= 0)
            return

        var wall = Date.now()
        if (Math.abs(tsMs - root._lastSeekTs) < 50 && (wall - root._lastSeekWall) < 100)
            return
        root._lastSeekTs = tsMs
        root._lastSeekWall = wall

        var id = root.cameraId !== "" ? root.cameraId : root.cameraName

        // Frigate's snapshot endpoint only accepts exact segment start times,
        // so an arbitrary seek timestamp often 404s. The recorded frame shows
        // up as soon as the clip worker starts; no preview request is needed.
        playbackSnapshot.source = ""

        root._seekGen++
        root._activeSeekGen = -1

        // When already playing, keep the current recorded frame on screen
        // while the new seek loads instead of dropping back to the live view.
        var wasPlayback = root.isPlayback && root.playbackReady

        root.isPlayback = true
        if (!wasPlayback) {
            root.playbackReady = false
            playbackVideo.queue = null
            playbackQueueConn.target = null
            root.playbackQueue = null
        }
        // A seek starts a fresh worker at 1x and unpaused. Keep the transport
        // UI in sync with that.
        if (timelineLoader.item) {
            timelineLoader.item.playbackPaused = false
            timelineLoader.item.playbackSpeed = 1
        }
        // Push the same reset to the backend so a worker reused by the seek
        // cannot stay paused at the old speed while the UI shows playing.
        if (frigateRef && id !== "") {
            if (typeof frigateRef.setPlaybackPaused === "function")
                frigateRef.setPlaybackPaused(id, false)
            if (typeof frigateRef.setPlaybackSpeed === "function")
                frigateRef.setPlaybackSpeed(id, 1)
        }
        root.loadSecs = 0
        root._returningLive = false
        forcePlaybackTimer.ticks = 0
        forcePlaybackTimer.stop()

        showTimelineBar()

        if (typeof frigateRef.startPlayback === "function")
            frigateRef.startPlayback(id, Math.floor(tsMs))
        else if (typeof frigateRef.seek === "function")
            frigateRef.seek(id, Math.floor(tsMs))

        if (typeof frigateRef.getPlaybackQueue === "function") {
            root.playbackQueue = frigateRef.getPlaybackQueue(id)
            playbackVideo.queue = root.playbackQueue
            playbackQueueConn.target = root.playbackQueue
        }

        if (timelineLoader.item) {
            timelineLoader.item.isPlayback = true
            timelineLoader.item.playbackPositionMs = tsMs
            timelineLoader.item.followLive = false
            if (typeof timelineLoader.item.resetPtsAnchor === "function")
                timelineLoader.item.resetPtsAnchor()
        }
    }

    function returnToLive() {
        if (root._returningLive)
            return
        if (!root.playbackReady && root.isPlayback)
            return

        root._returningLive = true

        var id = root.cameraId !== "" ? root.cameraId : root.cameraName

        root.isPlayback = false
        root.playbackReady = false
        root.loadSecs = 0
        root._activeSeekGen = -1
        playbackSnapshot.source = ""
        forcePlaybackTimer.stop()

        playbackVideo.queue = null
        root.playbackQueue = null
        playbackQueueConn.target = null

        if (timelineLoader.item) {
            timelineLoader.item.isPlayback = false
            timelineLoader.item.playbackPositionMs = 0
            timelineLoader.item.followLive = true
            if (typeof timelineLoader.item.applyDefaultView === "function")
                timelineLoader.item.applyDefaultView()
        }

        if (frigateRef && typeof frigateRef.switchToLive === "function")
            frigateRef.switchToLive(id)

        if (typeof liveLayers.resumeMain === "function")
            liveLayers.resumeMain(id)
        else if (typeof liveLayers.startLive === "function")
            liveLayers.startLive()

        root.mainQueue = liveLayers.mainQueue
        root.trueMain = false
        if (frigateRef && typeof frigateRef.isFullscreenTrueMain === "function")
            root.trueMain = frigateRef.isFullscreenTrueMain(id)

        Qt.callLater(function() {
            root._returningLive = false
        })
    }

    // Recordings, event ticks, and motion ticks share FrigateTimeline's caches.
    function loadTimelineData() {
        if (!frigateRef)
            return
        var id = root.cameraId !== "" ? root.cameraId : root.cameraName
        if (id === "")
            return

        if (timelineLoader.item) {
            timelineLoader.item.timelineLoading = true
            timelineLoader.item.refreshing = true
        }

        if (typeof frigateRef.getRecordingsForCamera === "function") {
            var cached = frigateRef.getRecordingsForCamera(id)
            if (cached && cached.length > 0)
                applyRecordings(cached)
        }

        // Cached motion for instant ticks
        if (typeof frigateRef.getMotionActivity === "function") {
            var mot = frigateRef.getMotionActivity(id)
            if (mot && mot.length > 0)
                applyMotion(mot)
        }

        // Reuse event ticks already loaded by the camera-grid timeline.
        if (typeof frigateRef.getEventsForCamera === "function")
            applyEvents(frigateRef.getEventsForCamera(id))

        if (typeof frigateRef.loadRecordings === "function")
            frigateRef.loadRecordings(id)
        if (typeof frigateRef.loadRecordingDays === "function")
            frigateRef.loadRecordingDays(id)

        // Playback shows real recorded data, so ask for a fresh range instead
        // of relying on a possibly stale disk cache.
        if (typeof frigateRef.loadRecordingsRange === "function") {
            var nowSec = Math.floor(Date.now() / 1000)
            frigateRef.loadRecordingsRange(id, nowSec - 6 * 3600, nowSec)
        }

        // Fetch the full default 24h view rather than the cached 6h wrapper,
        // so the whole timeline has motion and event ticks immediately.
        var dataNow = Math.floor(Date.now() / 1000)
        if (typeof frigateRef.loadMotionActivityRange === "function")
            frigateRef.loadMotionActivityRange(id, dataNow - 24 * 3600, dataNow)
        else if (typeof frigateRef.loadMotionActivity === "function")
            frigateRef.loadMotionActivity(id)
        if (typeof frigateRef.loadEventsRange === "function")
            frigateRef.loadEventsRange(id, dataNow - 24 * 3600, dataNow)
        else if (typeof frigateRef.loadEvents === "function")
            frigateRef.loadEvents(id)

        recordingsPollTimer.tries = 0
        recordingsPollTimer.start()
    }

    function ensureLiveQueues(id) {
        if (!frigateRef || id === "")
            return
        if (!root.subQueue && typeof frigateRef.getQueue === "function")
            root.subQueue = frigateRef.getQueue(id)
        if (!root.mainQueue && typeof frigateRef.getFullscreenQueue === "function")
            root.mainQueue = frigateRef.getFullscreenQueue(id)
        liveLayers.subQueue = root.subQueue
        liveLayers.mainQueue = root.mainQueue
    }

    function open() {
        closeEnabled = false
        isPlayback = false
        playbackReady = false
        loadSecs = 0
        playbackSnapshot.source = ""
        timelinePointerInside = false
        _returningLive = false
        _seekGen = 0
        _activeSeekGen = -1
        _lastSeekTs = -1
        trueMain = false
        seekArmed = true
        visible = true
        forceActiveFocus()
        closeArmTimer.restart()
        apiConn.target = frigateRef

        var id = root.cameraId !== "" ? root.cameraId : root.cameraName
        var pending = root.pendingSeekMs
        root.pendingSeekMs = -1

        // Start generating this hour's VOD playlist while the user is still
        // looking at the timeline, so the first recorded click is ~1s.
        if (frigateRef && id !== "" && typeof frigateRef.warmRecordings === "function")
            frigateRef.warmRecordings(id, pending > 0 ? pending : Date.now())

        liveLayers.cameraId = root.cameraId
        liveLayers.cameraName = root.cameraName
        liveLayers.frigateRef = root.frigateRef

        if (pending > 0 && id !== "") {
            root.isPlayback = true
            root.playbackReady = false

            ensureLiveQueues(id)
            liveLayers.isPlayback = true
            liveLayers.playbackReady = false
            if (typeof liveLayers.startLive === "function")
                liveLayers.startLive()

            playbackQueueConn.target = null
            playbackVideo.queue = null
            root.playbackQueue = null

            if (timelineLoader.item) {
                timelineLoader.item.isPlayback = true
                timelineLoader.item.playbackPositionMs = pending
                timelineLoader.item.collapsed = false
                timelineLoader.item.allowAutoReveal = true
            }

            applyTimelineCamera()
            loadTimelineData()

            seekArmed = true
            onTimelineSeek(pending)
            return
        }

        liveLayers.subQueue = root.subQueue
        liveLayers.mainQueue = root.mainQueue

        if (frigateRef && id !== "") {
            if (typeof frigateRef.switchToLive === "function")
                frigateRef.switchToLive(id)
            else if (typeof frigateRef.stopPlayback === "function")
                frigateRef.stopPlayback(id)
        }

        liveLayers.isPlayback = false
        liveLayers.playbackReady = false
        liveLayers.startLive()

        playbackQueueConn.target = null
        playbackVideo.queue = null
        root.playbackQueue = null

        if (timelineLoader.item) {
            timelineLoader.item.isPlayback = false
            timelineLoader.item.playbackPositionMs = 0
            timelineLoader.item.collapsed = true
            timelineLoader.item.allowAutoReveal = false
        }

        applyTimelineCamera()
        loadTimelineData()

        Qt.callLater(function() {
            seekArmed = true
        })
    }

    function close() {
        var id = root.cameraId !== "" ? root.cameraId : root.cameraName

        forcePlaybackTimer.stop()
        liveLayers.stopLive()

        playbackQueueConn.target = null
        playbackVideo.queue = null
        root.mainQueue = null
        root.subQueue = null
        root.playbackQueue = null
        root.trueMain = false
        root.pendingSeekMs = -1

        if (frigateRef && typeof frigateRef.stopFullscreenStream === "function")
            frigateRef.stopFullscreenStream(id)

        if (frigateRef) {
            if (typeof frigateRef.switchToLive === "function")
                frigateRef.switchToLive(id)
            else if (typeof frigateRef.stopPlayback === "function")
                frigateRef.stopPlayback(id)
        }

        isPlayback = false
        playbackReady = false
        loadSecs = 0
        playbackSnapshot.source = ""
        timelinePointerInside = false
        _returningLive = false
        _seekGen = 0
        _activeSeekGen = -1
        seekArmed = false
        seekArmTimer.stop()
        closeArmTimer.stop()
        timelineHideTimer.stop()
        recordingsPollTimer.stop()
        closeEnabled = false
        visible = false

        if (timelineLoader.item) {
            timelineLoader.item.allowAutoReveal = false
            timelineLoader.item.collapsed = true
            timelineLoader.item.isPlayback = false
            if (typeof timelineLoader.item.clearExportRange === "function")
                timelineLoader.item.clearExportRange()
            if (timelineLoader.item.exportConfirm && timelineLoader.item.exportConfirm.visible)
                timelineLoader.item.exportConfirm.close()
        }
    }
}