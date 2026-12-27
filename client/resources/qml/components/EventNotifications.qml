import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import QtCore
import PxOpen 1.0

Item {
    id: notifier

    property var frigateRef
    property var mainWindow

    property var queue: []
    property var current: null
    property var seenIds: ({})
    property var failedImages: ({})
    property real lastSeenSec: 0

    Settings {
        id: notifSettings
        category: "general"
        property bool eventNotificationsEnabled: false
        property real eventNotificationMinScore: 0.5
        property string eventNotificationLabel: ""
    }

    function startSecOf(ev) {
        return Number(ev && ev.start || 0)
    }

    function poll() {
        if (!frigateRef || typeof frigateRef.pollRecentEvents !== "function")
            return
        notifSettings.sync()
        if (!notifSettings.eventNotificationsEnabled)
            return
        var nowSec = Math.floor(Date.now() / 1000)
        if (lastSeenSec <= 0)
            lastSeenSec = nowSec
        frigateRef.pollRecentEvents(nowSec - 60, nowSec)
    }

    Timer {
        interval: 30000
        repeat: true
        running: notifier.frigateRef !== null && notifier.frigateRef !== undefined
        onTriggered: notifier.poll()
    }

    Component.onCompleted: Qt.callLater(poll)

    Connections {
        target: frigateRef
        ignoreUnknownSignals: true

        function onRecentEventsLoaded(list) {
            notifSettings.sync()
            if (!notifSettings.eventNotificationsEnabled)
                return

            var minScore = Number(notifSettings.eventNotificationMinScore) || 0
            var wanted = ("" + (notifSettings.eventNotificationLabel || "")).trim().toLowerCase()
            var nowSec = Math.floor(Date.now() / 1000)
            var added = []
            var items = list || []
            for (var i = 0; i < items.length; ++i) {
                var ev = items[i]
                var id = "" + (ev.id || "")
                var sec = startSecOf(ev)
                if (id === "" || seenIds[id] || sec < lastSeenSec || sec > nowSec)
                    continue
                var label = "" + (ev.label || "object")
                if (wanted.length && label.toLowerCase() !== wanted)
                    continue
                var score = Number(ev.score || 0)
                if (score < minScore)
                    continue
                seenIds[id] = true
                added.push({
                    id: id,
                    camera: "" + (ev.camera || ""),
                    label: label,
                    score: score,
                    startSec: sec,
                    imageUrl: notifier.failedImages[id] ? ""
                             : (("" + (ev.thumbnail || "")) !== ""
                                ? ("" + ev.thumbnail) : ("" + (ev.snapshot || "")))
                })
            }
            if (secMax(items) > lastSeenSec)
                lastSeenSec = secMax(items)
            if (added.length === 0)
                return

            var q = queue.slice()
            for (var j = 0; j < added.length; ++j)
                q.push(added[j])
            queue = q
            pump()
        }
    }

    function secMax(items) {
        var m = 0
        for (var i = 0; i < (items || []).length; ++i) {
            var s = startSecOf(items[i])
            if (s > m)
                m = s
        }
        return m
    }

    function pump() {
        if (current || queue.length === 0)
            return
        current = queue[0]
        queue = queue.slice(1)
        notificationWindow.show()
        notificationWindow.requestActivate()
        displayTimer.restart()
    }

    function dismiss() {
        current = null
        notificationWindow.hide()
        displayTimer.stop()
        Qt.callLater(pump)
    }

    Timer {
        id: displayTimer
        interval: 6000
        onTriggered: notifier.dismiss()
    }

    ApplicationWindow {
        id: notificationWindow
        flags: Qt.Tool | Qt.WindowStaysOnTopHint | Qt.FramelessWindowHint
        width: 420
        height: 100
        visible: false
        color: "transparent"

        x: Screen.width - width - 16
        y: Screen.height - height - 16

        Rectangle {
            anchors.fill: parent
            color: "#16161C"
            border.color: "#3A3A48"
            border.width: 1
            radius: 8

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 4
                color: "#6A8AFF"
            }

            Image {
                id: eventImage
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 96
                height: 72
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                source: notifier.current ? (notifier.current.imageUrl || "") : ""
                visible: source.toString().length > 0 && status === Image.Ready
                onStatusChanged: {
                    if (status === Image.Error && notifier.current
                        && notifier.current.id) {
                        var next = ({})
                        var old = notifier.failedImages || ({})
                        for (var k in old)
                            next[k] = old[k]
                        next[notifier.current.id] = true
                        notifier.failedImages = next
                    }
                }
            }

            ColumnLayout {
                anchors.left: eventImage.visible ? eventImage.right : parent.left
                anchors.leftMargin: eventImage.visible ? 10 : 16
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: notifier.current ? (notifier.current.camera + "  ·  " + notifier.current.label) : ""
                    color: "#FFFFFF"
                    font.pixelSize: 14
                    font.bold: true
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: notifier.current
                          ? ("Score " + Math.round(notifier.current.score * 100) + "%  ·  "
                             + Qt.formatDateTime(new Date(notifier.current.startSec * 1000), "HH:mm:ss"))
                          : ""
                    color: "#9AA0A6"
                    font.pixelSize: 11
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onClicked: {
                    var ev = notifier.current
                    notifier.dismiss()
                    if (ev && notifier.mainWindow && typeof notifier.mainWindow.viewEvent === "function")
                        notifier.mainWindow.viewEvent(ev.camera, ev.startSec)
                }
            }

            Rectangle {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 6
                width: 18
                height: 18
                radius: 3
                color: closeArea.containsMouse ? "#404060" : "#2A2A32"
                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: "white"
                    font.pixelSize: 14
                }
                MouseArea {
                    id: closeArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: notifier.dismiss()
                }
            }
        }
    }
}
