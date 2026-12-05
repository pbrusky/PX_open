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
                var elapsed = Date.now() - restartStartedAt
                // Wait until Frigate is actually back with cameras.
                // Empty list means Frigate is still down — keep polling.
                if (list.length > 0 && elapsed >= 4000) {
                    stopRestartFlow()
                } else if (elapsed >= 90000) {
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