import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15

ApplicationWindow {
    id: restartPopup
    objectName: "RestartPopup"

    width: 600
    height: 300
    title: "Frigate Restarting"
    color: "#111111"
    visible: false

    property var mainWindow
    property var frigateRef

    x: mainWindow ? mainWindow.x + (mainWindow.width - width) / 2 : Screen.width / 2 - width / 2
    y: mainWindow ? mainWindow.y + (mainWindow.height - height) / 2 : Screen.height / 2 - height / 2

    function open() {
        show()
        if (typeof requestActivate === "function")
            requestActivate()
    }

    function close() {
        hide()
    }

    Item {
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 30
            spacing: 20

            Text {
                text: "Frigate is restarting…"
                color: "white"
                font.pixelSize: 36
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
            }

            Text {
                text: "Please wait while Frigate and go2rtc restart.\nCameras will reload automatically."
                color: "#cccccc"
                font.pixelSize: 18
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
            }

            Item {
                width: 70
                height: 70
                Layout.alignment: Qt.AlignHCenter

                Canvas {
                    anchors.fill: parent
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.reset()
                        ctx.lineWidth = 6
                        ctx.strokeStyle = "white"
                        ctx.beginPath()
                        ctx.arc(width / 2, height / 2, width / 3, 0, Math.PI * 1.5)
                        ctx.stroke()
                    }
                    Component.onCompleted: requestPaint()
                }

                RotationAnimator on rotation {
                    from: 0
                    to: 360
                    duration: 900
                    loops: Animation.Infinite
                    running: restartPopup.visible
                }
            }
        }
    }
}