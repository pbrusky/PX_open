import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import PxOpen 1.0

ApplicationWindow {
    id: onvifPopup
    objectName: "OnvifDiscoveryPopup"

    width: 760
    height: 700
    title: "ONVIF Discovery"
    color: NxStyle.surfaceAlt

    signal closeRequested()

    property var mainWindow
    property var frigateRef: null
    property var addCameraPopupRef: null
    property bool _closing: false

    x: mainWindow ? mainWindow.x + (mainWindow.width - width) / 2 : Screen.width / 2 - width / 2
    y: mainWindow ? mainWindow.y + (mainWindow.height - height) / 2 : Screen.height / 2 - height / 2

    function handleClosing() {
        if (_closing)
            return
        _closing = true
        closeRequested()
    }

    onClosing: handleClosing()

    // Loaded by the Add/Edit Camera windows rather than PopupManager, so
    // show itself on creation.
    Component.onCompleted: {
        show()
        if (typeof requestActivate === "function")
            requestActivate()
    }

    property var devices: []
    property bool discoveryRunning: false
    property var progressLines: []

    // Camera chosen while waiting for getRtsp()
    property string pendingAddress: ""
    property string pendingUser: ""
    property string pendingPass: ""

    Item {
        id: container
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 12

            // Title bar with close icon
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 26

                Text {
                    anchors.centerIn: parent
                    text: "ONVIF Discovery"
                    color: NxStyle.text
                    font.pixelSize: 20
                    font.bold: true
                }

                Image {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: 14
                    fillMode: Image.PreserveAspectFit
                    source: "qrc:/app/assets/icons/nx/close.svg"
                    opacity: onvifCloseArea.containsMouse ? 1.0 : 0.55

                    MouseArea {
                        id: onvifCloseArea
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: onvifPopup.closeRequested()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: NxStyle.border
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 16
                rowSpacing: 8

                Text {
                    text: "Username"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                    Layout.fillWidth: true
                }
                Text {
                    text: "Password"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                    Layout.fillWidth: true
                }

                TextField {
                    id: userField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: passField
                    placeholderText: "admin (optional)"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    background: Rectangle {
                        color: NxStyle.background
                        border.color: userField.activeFocus ? NxStyle.accent : NxStyle.border
                        border.width: userField.activeFocus ? 2 : 1
                        radius: 2
                    }
                }

                TextField {
                    id: passField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.backtab: userField
                    placeholderText: "password (optional)"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    echoMode: TextInput.Password
                    background: Rectangle {
                        color: NxStyle.background
                        border.color: passField.activeFocus ? NxStyle.accent : NxStyle.border
                        border.width: passField.activeFocus ? 2 : 1
                        radius: 2
                    }

                    onAccepted: {
                        devices = []
                        progressLines = []
                        discoveryRunning = true
                        if (frigateRef)
                            frigateRef.discoverOnvif(userField.text, passField.text)
                    }
                }
            }

            Button {
                id: scanButton
                text: discoveryRunning ? "Scanning..." : "Start Discovery"
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                enabled: !discoveryRunning

                onClicked: {
                    devices = []
                    progressLines = []
                    discoveryRunning = true
                    if (frigateRef)
                        frigateRef.discoverOnvif(userField.text, passField.text)
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 70
                radius: 2
                color: NxStyle.surface
                border.color: NxStyle.border
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: {
                        if (discoveryRunning) {
                            if (progressLines.length > 0)
                                return progressLines[progressLines.length - 1]
                            return "Scanning for ONVIF devices on the network..."
                        }
                        return devices.length > 0
                               ? "Scan completed — " + devices.length + " device(s) found"
                               : "Ready to scan"
                    }
                    width: parent.width - 16
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                    color: discoveryRunning ? NxStyle.warning : NxStyle.textMuted
                    font.pixelSize: 13
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                bottomMargin: 4
                model: devices

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                    contentItem: Rectangle {
                        implicitWidth: 4
                        radius: 2
                        color: NxStyle.borderStrong
                    }
                }

                delegate: Rectangle {
                    width: ListView.view.width
                    height: 170
                    radius: 2
                    color: hovered ? NxStyle.surfaceHover : NxStyle.surface
                    border.color: NxStyle.border
                    border.width: 1

                    property bool hovered: false

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: parent.hovered = true
                        onExited: parent.hovered = false
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 6

                        Text {
                            text: (modelData.manufacturer && modelData.model)
                                  ? modelData.manufacturer + " " + modelData.model
                                  : modelData.address
                            color: NxStyle.text
                            font.pixelSize: 15
                            font.bold: true
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: "IP: " + modelData.address
                            color: NxStyle.textMuted
                            font.pixelSize: 12
                            Layout.fillWidth: true
                        }
                        Text {
                            text: "Protocol: " + (modelData.protocol || "ONVIF")
                            color: NxStyle.textMuted
                            font.pixelSize: 12
                            Layout.fillWidth: true
                        }
                        Text {
                            text: "Firmware: " + (modelData.firmware || "Unknown")
                            color: NxStyle.textMuted
                            font.pixelSize: 12
                            Layout.fillWidth: true
                        }
                        Text {
                            text: "Serial: " + (modelData.serial || "N/A")
                            color: NxStyle.textMuted
                            font.pixelSize: 12
                            Layout.fillWidth: true
                        }

                        Item { Layout.fillHeight: true }

                        Button {
                            text: "Use This Camera"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32

                            onClicked: {
                                if (!addCameraPopupRef || !frigateRef)
                                    return

                                pendingAddress = modelData.address || ""
                                pendingUser = userField.text
                                pendingPass = passField.text

                                // Prefill credentials / IP on Add Camera form immediately
                                applyIdentityToAddPopup(pendingAddress, pendingUser, pendingPass)

                                frigateRef.getRtsp(
                                    pendingAddress,
                                    pendingUser,
                                    pendingPass
                                )
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: NxStyle.border
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Item { Layout.fillWidth: true }

                Button {
                    text: "Close"
                    Layout.preferredWidth: 90
                    Layout.preferredHeight: 30
                    onClicked: onvifPopup.closeRequested()
                }
            }
        }
    }

    Connections {
        target: frigateRef ? frigateRef : null
        ignoreUnknownSignals: true

        function onOnvifDevicesDiscovered(devicesList) {
            discoveryRunning = false
            devices = devicesList
        }

        function onOnvifProgress(lines) {
            progressLines = lines || []
        }

        function onRtspResolved(rtsp) {
            if (!addCameraPopupRef) {
                console.warn("ONVIF: addCameraPopupRef is undefined")
                closeRequested()
                return
            }

            var mainUrl = normalizeMainRtsp(rtsp || "")
            var subUrl = deriveSubFromMain(mainUrl)

            // New AddCameraPopup fields (main + sub)
            applyStreamsToAddPopup(mainUrl, subUrl)
            applyIdentityToAddPopup(pendingAddress, pendingUser, pendingPass)

            closeRequested()
        }

        function onOnvifError(message) {
            discoveryRunning = false
            console.warn("ONVIF error:", message)
        }
    }

    function applyIdentityToAddPopup(address, user, pass) {
        if (!addCameraPopupRef)
            return

        // Prefer TextField ids if present
        if (addCameraPopupRef.ipInput)
            addCameraPopupRef.ipInput.text = address || ""
        if (addCameraPopupRef.userInput)
            addCameraPopupRef.userInput.text = user || ""
        if (addCameraPopupRef.passInput)
            addCameraPopupRef.passInput.text = pass || ""

        // Also set properties used by helpers
        if (typeof addCameraPopupRef.username !== "undefined")
            addCameraPopupRef.username = user || ""
        if (typeof addCameraPopupRef.password !== "undefined")
            addCameraPopupRef.password = pass || ""
    }

    function applyStreamsToAddPopup(mainUrl, subUrl) {
        if (!addCameraPopupRef)
            return

        // TextFields in new AddCameraPopup
        if (addCameraPopupRef.mainRtspInput)
            addCameraPopupRef.mainRtspInput.text = mainUrl || ""
        if (addCameraPopupRef.subRtspInput)
            addCameraPopupRef.subRtspInput.text = subUrl || mainUrl || ""

        // Properties used by getMainUrl / getSubUrl
        if (typeof addCameraPopupRef.mainStreamUrl !== "undefined")
            addCameraPopupRef.mainStreamUrl = mainUrl || ""
        if (typeof addCameraPopupRef.subStreamUrl !== "undefined")
            addCameraPopupRef.subStreamUrl = subUrl || mainUrl || ""

        // Backward compatibility if old single-field popup still exists
        if (addCameraPopupRef.rtspField)
            addCameraPopupRef.rtspField.text = mainUrl || ""
        if (typeof addCameraPopupRef.streamUrl !== "undefined")
            addCameraPopupRef.streamUrl = mainUrl || ""
    }

    function normalizeMainRtsp(mainUrl) {
        if (!mainUrl || mainUrl.indexOf("rtsp://") !== 0)
            return mainUrl

        var u = mainUrl

        // Hikvision-style
        if (u.indexOf("/Channels/102") >= 0)
            return u.replace("/Channels/102", "/Channels/101")
        if (u.indexOf("/Channels/2") >= 0 && u.indexOf("/Channels/20") < 0)
            return u.replace("/Channels/2", "/Channels/1")

        // Dahua-style / reolink-style
        if (u.indexOf("subtype=1") >= 0)
            return u.replace("subtype=1", "subtype=0")

        return u
    }

    // Best-effort substream from a main RTSP URL
    function deriveSubFromMain(mainUrl) {
        if (!mainUrl || mainUrl.indexOf("rtsp://") !== 0)
            return mainUrl

        var u = mainUrl

        // Hikvision-style
        if (u.indexOf("/Channels/101") >= 0)
            return u.replace("/Channels/101", "/Channels/102")
        if (u.indexOf("/Channels/1") >= 0 && u.indexOf("/Channels/10") < 0)
            return u.replace("/Channels/1", "/Channels/2")

        // Dahua-style
        if (u.indexOf("subtype=0") >= 0)
            return u.replace("subtype=0", "subtype=1")

        // Reolink / others — keep main if unknown
        return u
    }
}
