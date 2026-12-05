import QtQuick 2.15

Item {
    id: root

    property var mainWindow
    property var frigateRef
    property var topbar
    property var sidebarWrapper
    property var contentLoader
    property var restartPopup
    property var frigatePollTimer
    property var popupManager

    property bool restartInProgress: false
    property bool restartDoneHandled: false
    property int postRestartAttempts: 0
    property real restartStartedAt: 0

    function dismissCurrentPopup() {
        if (popupManager && typeof popupManager.closePopup === "function") {
            popupManager.closePopup()
            return
        }
        if (mainWindow && mainWindow.popupManager)
            mainWindow.popupManager.closePopup()
    }

    function showRestartOverlay() {
        dismissCurrentPopup()

        restartInProgress = true
        restartDoneHandled = false
        postRestartAttempts = 0
        restartStartedAt = Date.now()

        if (restartPopup) {
            restartPopup.z = 2000000
            if (typeof restartPopup.open === "function")
                restartPopup.open()
            else
                restartPopup.visible = true
        }

        restartMaxTimer.restart()
        pollDelayTimer.restart()
        restartStatusTimer.restart()
        if (frigateRef && typeof frigateRef.checkRestartStatus === "function")
            frigateRef.checkRestartStatus()
    }

    function startRestartFlow() {
        dismissCurrentPopup()
        Qt.callLater(showRestartOverlay)
    }

    function stopRestartFlow() {
        restartInProgress = false

        if (pollDelayTimer.running)
            pollDelayTimer.stop()
        if (restartMaxTimer.running)
            restartMaxTimer.stop()
        if (restartStatusTimer.running)
            restartStatusTimer.stop()
        if (postRestartRetryTimer.running)
            postRestartRetryTimer.stop()
        postRestartAttempts = 0

        if (frigatePollTimer && frigatePollTimer.running)
            frigatePollTimer.stop()

        if (restartPopup) {
            if (typeof restartPopup.close === "function")
                restartPopup.close()
            else
                restartPopup.visible = false
        }
    }

    Timer {
        id: pollDelayTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (!restartInProgress)
                return
            if (frigatePollTimer) {
                frigatePollTimer.interval = 2000
                frigatePollTimer.start()
            }
            if (frigateRef)
                frigateRef.loadCameras()
        }
    }

    Timer {
        id: restartMaxTimer
        interval: 90000
        repeat: false
        onTriggered: {
            if (restartInProgress) {
                if (frigateRef)
                    frigateRef.loadCameras()
                stopRestartFlow()
            }
        }
    }

    Timer {
        id: restartStatusTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (!restartInProgress)
                return
            if (frigateRef && typeof frigateRef.checkRestartStatus === "function")
                frigateRef.checkRestartStatus()
        }
    }

    Timer {
        id: postRestartRetryTimer
        interval: 2000
        repeat: true
        onTriggered: {
            if (!restartInProgress) {
                stop()
                return
            }
            postRestartAttempts++
            if (postRestartAttempts > 60) {
                stop()
                stopRestartFlow()
                return
            }
            if (frigateRef)
                frigateRef.loadCameras()
        }
    }

    Connections {
        target: frigateRef
        ignoreUnknownSignals: true

        function onModuleInformationReceived(name, version, status, systemId, moduleId) {
            if (!mainWindow)
                return
            var id = (systemId === undefined || systemId === null) ? "" : ("" + systemId).trim()
            if (id && id !== "{11111111-2222-3333-4444-555555555555}")
                mainWindow.systemId = id
        }

        function onRestartStatusResult(running) {
            if (!restartInProgress || running || restartDoneHandled)
                return
            if (Date.now() - restartStartedAt < 1500)
                return
            restartDoneHandled = true
            postRestartAttempts = 0
            if (frigateRef)
                frigateRef.loadCameras()
            postRestartRetryTimer.restart()
        }

        function onCamerasLoaded(list) {
            if (!list)
                list = []

            mainWindow.cameraList = list
            if (sidebarWrapper)
                sidebarWrapper.cameraList = list

            if (contentLoader.item &&
                contentLoader.item.objectName === "ServerView" &&
                contentLoader.item.updateCameras) {
                contentLoader.item.updateCameras(list)
            }

            mainWindow.camerasLoaded(list)

            if (restartInProgress) {
                // Keep the overlay up until cameras actually come back.
                if (restartDoneHandled && list.length > 0) {
                    postRestartRetryTimer.stop()
                    stopRestartFlow()
                }
                return
            }

            if (frigatePollTimer && frigatePollTimer.running)
                frigatePollTimer.stop()

            if (restartPopup) {
                if (typeof restartPopup.close === "function")
                    restartPopup.close()
                else
                    restartPopup.visible = false
            }
        }

        function onCameraOffline(name) {
            for (var i = 0; i < mainWindow.cameraList.length; ++i)
                if (mainWindow.cameraList[i].name === name)
                    mainWindow.cameraList[i].isOnline = false

            if (sidebarWrapper)
                sidebarWrapper.cameraList = mainWindow.cameraList
            mainWindow.cameraOffline(name)
        }

        function onCameraOnline(name) {
            for (var i = 0; i < mainWindow.cameraList.length; ++i)
                if (mainWindow.cameraList[i].name === name)
                    mainWindow.cameraList[i].isOnline = true

            if (sidebarWrapper)
                sidebarWrapper.cameraList = mainWindow.cameraList
            mainWindow.cameraOnline(name)
        }

        function onCameraAddResult(ok, message) {
            if (ok)
                startRestartFlow()
            else
                dismissCurrentPopup()
        }

        function onCameraEditResult(ok, message) {
            if (ok)
                startRestartFlow()
            else
                dismissCurrentPopup()
        }

        function onCameraRemoveResult(ok, message) {
            if (mainWindow)
                mainWindow.pendingRemoveCameraId = ""
            if (ok)
                startRestartFlow()
            else
                dismissCurrentPopup()
        }

        function onFrigateConfigSaved(ok, message) {
            if (ok)
                startRestartFlow()
            else
                dismissCurrentPopup()
        }

        function onGo2rtcConfigSaved(ok, message) {
            if (ok)
                startRestartFlow()
            else
                dismissCurrentPopup()
        }
    }

    Connections {
        target: topbar
        ignoreUnknownSignals: true

        function onDisconnectRequested() {
            stopRestartFlow()

            if (frigateRef) {
                if (typeof frigateRef.stopAllFullscreenStreams === "function")
                    frigateRef.stopAllFullscreenStreams()
                if (typeof frigateRef.stopAllStreams === "function")
                    frigateRef.stopAllStreams()

                if (typeof frigateRef.setModuleServer === "function")
                    frigateRef.setModuleServer("")
                if (typeof frigateRef.setServer === "function")
                    frigateRef.setServer("")
                else
                    frigateRef.server = ""
                if (typeof frigateRef.setServerIp === "function")
                    frigateRef.setServerIp("")
                else
                    frigateRef.serverIp = ""
            }

            if (mainWindow) {
                mainWindow.cameraList = []
                mainWindow.selectedCameraId = ""
                mainWindow.serverName = ""
                mainWindow.pendingRemoveCameraId = ""
                mainWindow.wasFullscreenBeforeMinimize = false
                mainWindow.isFullscreen = false
            }
            if (sidebarWrapper)
                sidebarWrapper.cameraList = []

            contentLoader.startupDone = false
            contentLoader.source = "qrc:/app/resources/qml/StartupPage.qml"

            mainWindow.showNormal()

            mainWindow.width = 1400
            mainWindow.height = 900
            mainWindow.x = (mainWindow.screen.width - mainWindow.width) / 2
            mainWindow.y = (mainWindow.screen.height - mainWindow.height) / 2

            topbar.isMaximized = false
        }

        function onAddCameraRequested() {
            if (contentLoader.item &&
                contentLoader.item.objectName === "ServerView" &&
                contentLoader.item.openAddCameraPopup) {
                contentLoader.item.openAddCameraPopup()
            }
        }

        function onExitRequested() {
            Qt.quit()
        }

        function onMinimizeRequested() {
            if (mainWindow)
                mainWindow.wasFullscreenBeforeMinimize = mainWindow.isFullscreen
            mainWindow.showMinimized()
        }

        function onMaximizeRequested() {
            if (mainWindow && typeof mainWindow.enterTrueFullscreen === "function") {
                mainWindow.enterTrueFullscreen()
            } else {
                mainWindow.showMaximized()
            }
            topbar.isMaximized = true
        }

        function onRestoreRequested() {
            if (mainWindow && typeof mainWindow.exitTrueFullscreen === "function") {
                mainWindow.exitTrueFullscreen()
            } else {
                mainWindow.showNormal()
            }

            mainWindow.width = 1400
            mainWindow.height = 900
            mainWindow.x = (mainWindow.screen.width - mainWindow.width) / 2
            mainWindow.y = (mainWindow.screen.height - mainWindow.height) / 2

            topbar.isMaximized = false
        }
    }
}