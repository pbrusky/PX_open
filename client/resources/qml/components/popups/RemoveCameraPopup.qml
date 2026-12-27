import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15

ApplicationWindow {
    id: removePopup
    objectName: "RemoveCameraPopup"

    width: 360
    height: 280
    title: "Remove Camera"
    color: "#000000"

    signal closeRequested()
    signal cameraRemoved()

    property var mainWindow
    property var popupManager
    property var frigateRef: null
    property string cameraId: ""
    property bool closing: false
    property bool _closing: false
    property var gridHost: null

    x: mainWindow ? mainWindow.x + (mainWindow.width - width) / 2 : Screen.width / 2 - width / 2
    y: mainWindow ? mainWindow.y + (mainWindow.height - height) / 2 : Screen.height / 2 - height / 2

    function handleClosing() {
        if (_closing)
            return
        _closing = true
        closeRequested()
    }

    onClosing: handleClosing()

    function forceClose() {
        if (closing)
            return
        closing = true
        closeRequested()
        if (popupManager && typeof popupManager.closePopup === "function")
            popupManager.closePopup()
        visible = false
        Qt.callLater(function() {
            if (removePopup)
                removePopup.destroy()
        })
    }

    // Remove ALL cameras from the grid first — remove script restarts
    // Frigate + go2rtc so any tile left in the grid will not play again.
    function clearGridBeforeRemove() {
        try {
            if (gridHost && typeof gridHost.clearAllFromGrid === "function") {
                gridHost.clearAllFromGrid()
                return
            }
            // Fallback: at least remove the camera being deleted
            if (gridHost && typeof gridHost.removeFromGrid === "function" && cameraId) {
                gridHost.removeFromGrid(cameraId)
            }
        } catch (e) {
            console.log("RemoveCameraPopup: grid clear error", e)
        }
    }

    Item {
        id: container
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 16

            Text {
                text: "Remove Camera"
                color: "white"
                font.pixelSize: 22
                Layout.alignment: Qt.AlignHCenter
            }

            Text {
                text: "Are you sure you want to remove this camera?"
                wrapMode: Text.WordWrap
                color: "#cccccc"
                font.pixelSize: 16
                Layout.fillWidth: true
            }

            Text {
                text: removePopup.cameraId
                color: "orange"
                font.pixelSize: 18
                Layout.alignment: Qt.AlignHCenter
            }

            Text {
                id: statusText
                text: ""
                color: "white"
                font.pixelSize: 14
                Layout.alignment: Qt.AlignHCenter
            }

            RowLayout {
                spacing: 12
                Layout.fillWidth: true

                Button {
                    id: removeBtn
                    text: "Remove"
                    Layout.fillWidth: true
                    enabled: !closing
                    onClicked: {
                        statusText.text = "Removing..."
                        statusText.color = "yellow"
                        removeBtn.enabled = false

                        // 1) Clear ALL tiles from grid first
                        clearGridBeforeRemove()

                        // 2) Then server remove (restarts Frigate + go2rtc)
                        if (frigateRef)
                            frigateRef.removeCamera(removePopup.cameraId)
                        else {
                            statusText.text = "Frigate not ready"
                            statusText.color = "red"
                            removeBtn.enabled = true
                        }
                    }
                }

                Button {
                    text: "Cancel"
                    Layout.fillWidth: true
                    enabled: !closing
                    onClicked: forceClose()
                }
            }
        }
    }

    Connections {
        target: frigateRef
        ignoreUnknownSignals: true
        function onCameraRemoveResult(ok, message) {
            statusText.text = message
            statusText.color = ok ? "lightgreen" : "red"
            forceClose()
            cameraRemoved()
        }
    }
}