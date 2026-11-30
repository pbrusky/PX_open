import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import PxOpen 1.0

Item {
    id: popupRoot
    objectName: "AddCameraPopup"

    anchors.fill: parent
    z: 999999

    signal closeRequested()

    property var popupManager
    property var frigateRef

    property string cameraId: ""
    property string mainStreamUrl: ""
    property string subStreamUrl: ""
    property string username: ""
    property string password: ""
    property bool enableRecording: true

    // Aliases so ONVIF / other popups can fill fields
    property alias ipInput: ipInput
    property alias userInput: userInput
    property alias passInput: passInput
    property alias mainRtspInput: mainRtspInput
    property alias subRtspInput: subRtspInput
    property alias idInput: idInput

    Loader {
        id: onvifLoader
        active: false
        anchors.fill: parent
        z: 1000000
        source: "qrc:/app/resources/qml/components/popups/OnvifDiscoveryPopup.qml"

        onLoaded: {
            item.frigateRef = popupRoot.frigateRef
            item.addCameraPopupRef = popupRoot

            item.closeRequested.connect(function() {
                onvifLoader.active = false
            })
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000AA"

        MouseArea {
            anchors.fill: parent
            onClicked: popupRoot.closeRequested()
        }
    }

    Rectangle {
        id: container
        width: Math.min(560, popupRoot.width - 40)
        height: Math.min(660, popupRoot.height - 40)
        anchors.centerIn: parent
        radius: 6
        color: NxStyle.surfaceAlt
        border.color: NxStyle.borderStrong
        border.width: 1

        // Absorb clicks on non-interactive parts of the dialog. Without this
        // shield, clicks on labels, gaps, or the dialog background fall through
        // to the dimming MouseArea behind it and close the dialog.
        MouseArea {
            anchors.fill: parent
            onClicked: {} // keep the dialog open
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 10

            // Title bar with close icon
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 26

                Text {
                    anchors.centerIn: parent
                    text: "Add Camera"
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
                    opacity: closeArea.containsMouse ? 1.0 : 0.55

                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: popupRoot.closeRequested()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: NxStyle.border
            }

            // Camera ID
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    text: "Camera ID"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                }
                TextField {
                    id: idInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: ipInput
                    KeyNavigation.backtab: cancelButton
                    placeholderText: "e.g. driveway"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    onTextChanged: popupRoot.cameraId = text
                    background: Rectangle {
                        color: NxStyle.background
                        border.color: NxStyle.border
                        border.width: 1
                        radius: 2
                    }
                }
            }

            // Camera IP
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    text: "Camera IP address"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                }
                TextField {
                    id: ipInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: mainRtspInput
                    KeyNavigation.backtab: idInput
                    placeholderText: "e.g. 10.0.0.64"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    onTextChanged: {
                        if (!mainRtspInput.text.startsWith("rtsp://"))
                            mainRtspInput.text = buildMainFromIp()
                        if (!subRtspInput.text.startsWith("rtsp://"))
                            subRtspInput.text = buildSubFromIp()
                    }
                    background: Rectangle {
                        color: NxStyle.background
                        border.color: NxStyle.border
                        border.width: 1
                        radius: 2
                    }
                }
            }

            // Main stream
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    text: "Main stream (fullscreen / record)"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                }
                TextField {
                    id: mainRtspInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: subRtspInput
                    KeyNavigation.backtab: ipInput
                    placeholderText: "Main RTSP (Channels/101)"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    onTextChanged: popupRoot.mainStreamUrl = text
                    background: Rectangle {
                        color: NxStyle.background
                        border.color: NxStyle.border
                        border.width: 1
                        radius: 2
                    }
                }
            }

            // Sub stream
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    text: "Sub stream (grid / multi-view)"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                }
                TextField {
                    id: subRtspInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: userInput
                    KeyNavigation.backtab: mainRtspInput
                    placeholderText: "Sub RTSP (Channels/102) — optional"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    onTextChanged: popupRoot.subStreamUrl = text
                    background: Rectangle {
                        color: NxStyle.background
                        border.color: NxStyle.border
                        border.width: 1
                        radius: 2
                    }
                }
            }

            // Credentials
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: "Username (optional)"
                        color: NxStyle.textMuted
                        font.pixelSize: 11
                        font.bold: true
                    }
                    TextField {
                        id: userInput
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        KeyNavigation.tab: passInput
                        KeyNavigation.backtab: subRtspInput
                        placeholderText: "Username"
                        placeholderTextColor: NxStyle.textMuted
                        color: NxStyle.text
                        selectedTextColor: NxStyle.text
                        selectionColor: NxStyle.accent
                        onTextChanged: {
                            popupRoot.username = text
                            if (ipInput.text.length > 0 && !mainRtspInput.text.startsWith("rtsp://"))
                                mainRtspInput.text = buildMainFromIp()
                            if (ipInput.text.length > 0 && !subRtspInput.text.startsWith("rtsp://"))
                                subRtspInput.text = buildSubFromIp()
                        }
                        background: Rectangle {
                            color: NxStyle.background
                            border.color: NxStyle.border
                            border.width: 1
                            radius: 2
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: "Password (optional)"
                        color: NxStyle.textMuted
                        font.pixelSize: 11
                        font.bold: true
                    }
                    TextField {
                        id: passInput
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        KeyNavigation.tab: recCheck
                        KeyNavigation.backtab: userInput
                        placeholderText: "Password"
                        placeholderTextColor: NxStyle.textMuted
                        color: NxStyle.text
                        selectedTextColor: NxStyle.text
                        selectionColor: NxStyle.accent
                        echoMode: TextInput.Password
                        onTextChanged: {
                            popupRoot.password = text
                            if (ipInput.text.length > 0 && !mainRtspInput.text.startsWith("rtsp://"))
                                mainRtspInput.text = buildMainFromIp()
                            if (ipInput.text.length > 0 && !subRtspInput.text.startsWith("rtsp://"))
                                subRtspInput.text = buildSubFromIp()
                        }
                        background: Rectangle {
                            color: NxStyle.background
                            border.color: NxStyle.border
                            border.width: 1
                            radius: 2
                        }
                    }
                }
            }

            CheckBox {
                id: recCheck
                KeyNavigation.tab: discoverButton
                KeyNavigation.backtab: passInput
                text: "Enable recording"
                checked: popupRoot.enableRecording
                onCheckedChanged: popupRoot.enableRecording = checked
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Button {
                    id: discoverButton
                    text: "Discover ONVIF"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    KeyNavigation.tab: testMainButton
                    KeyNavigation.backtab: recCheck
                    onClicked: onvifLoader.active = true
                }

                Button {
                    id: testMainButton
                    text: "Test Main"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    KeyNavigation.tab: testSubButton
                    KeyNavigation.backtab: discoverButton
                    onClicked: {
                        var url = mainRtspInput.text.startsWith("rtsp://")
                                   ? mainRtspInput.text
                                   : getMainUrl()

                        if (!url || url === "") {
                            rtspStatus.text = "Main RTSP required"
                            rtspStatus.color = NxStyle.offline
                            return
                        }

                        rtspStatus.text = "Testing main: " + url
                        rtspStatus.color = NxStyle.warning

                        if (frigateRef)
                            frigateRef.testRtsp(url)
                        else {
                            rtspStatus.text = "Backend not ready"
                            rtspStatus.color = NxStyle.offline
                        }
                    }
                }

                Button {
                    id: testSubButton
                    text: "Test Sub"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    KeyNavigation.tab: saveButton
                    KeyNavigation.backtab: testMainButton
                    onClicked: {
                        var url = subRtspInput.text.startsWith("rtsp://")
                                   ? subRtspInput.text
                                   : getSubUrl()

                        if (!url || url === "") {
                            rtspStatus.text = "Sub RTSP empty"
                            rtspStatus.color = NxStyle.offline
                            return
                        }

                        rtspStatus.text = "Testing sub: " + url
                        rtspStatus.color = NxStyle.warning

                        if (frigateRef)
                            frigateRef.testRtsp(url)
                        else {
                            rtspStatus.text = "Backend not ready"
                            rtspStatus.color = NxStyle.offline
                        }
                    }
                }
            }

            Text {
                id: rtspStatus
                Layout.fillWidth: true
                text: ""
                color: NxStyle.text
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }

            Item { Layout.fillHeight: true }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: NxStyle.border
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Item { Layout.fillWidth: true }

                Button {
                    id: cancelButton
                    text: "Cancel"
                    Layout.preferredWidth: 90
                    Layout.preferredHeight: 30
                    KeyNavigation.tab: saveButton
                    KeyNavigation.backtab: testSubButton
                    onClicked: popupRoot.closeRequested()
                }

                Button {
                    id: saveButton
                    text: "Save"
                    Layout.preferredWidth: 90
                    Layout.preferredHeight: 30
                    KeyNavigation.tab: idInput
                    KeyNavigation.backtab: cancelButton

                    onClicked: {
                        if (popupRoot.cameraId.length === 0) {
                            rtspStatus.text = "Camera ID required"
                            rtspStatus.color = NxStyle.offline
                            return
                        }

                        var mainUrl = mainRtspInput.text.startsWith("rtsp://")
                                      ? mainRtspInput.text
                                      : getMainUrl()

                        var subUrl = subRtspInput.text.startsWith("rtsp://")
                                     ? subRtspInput.text
                                     : getSubUrl()

                        if (!mainUrl || mainUrl === "") {
                            rtspStatus.text = "Main RTSP required"
                            rtspStatus.color = NxStyle.offline
                            return
                        }

                        if (!subUrl || subUrl === "")
                            subUrl = mainUrl

                        rtspStatus.text = "Adding camera…"
                        rtspStatus.color = NxStyle.warning
                        saveButton.enabled = false

                        if (frigateRef)
                            frigateRef.addCamera(popupRoot.cameraId, mainUrl, subUrl, popupRoot.enableRecording)
                        else {
                            rtspStatus.text = "Backend not ready"
                            rtspStatus.color = NxStyle.offline
                            saveButton.enabled = true
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: popupRoot.frigateRef
        ignoreUnknownSignals: true

        function onRtspTestResult(ok, message) {
            rtspStatus.text = message
            rtspStatus.color = ok ? NxStyle.online : NxStyle.offline
        }

        function onCameraAddResult(ok, message) {
            saveButton.enabled = true

            if (ok) {
                rtspStatus.text = "Camera added successfully"
                rtspStatus.color = NxStyle.online

                if (popupRoot.popupManager) {
                    popupRoot.popupManager.closePopup()
                    popupRoot.popupManager.openRestartFrigatePopup()
                } else {
                    popupRoot.visible = false
                }
            } else {
                rtspStatus.text = message
                rtspStatus.color = NxStyle.offline
            }
        }
    }

    function authPrefix() {
        if (username.length > 0 && password.length > 0)
            return username + ":" + password + "@"
        return ""
    }

    function buildMainFromIp() {
        if (ipInput.text.length === 0)
            return ""
        return "rtsp://" + authPrefix() + ipInput.text +
               ":554/Streaming/Channels/101?transportmode=unicast&profile=Profile_1"
    }

    function buildSubFromIp() {
        if (ipInput.text.length === 0)
            return ""
        return "rtsp://" + authPrefix() + ipInput.text +
               ":554/Streaming/Channels/102?transportmode=unicast&profile=Profile_1"
    }

    function getMainUrl() {
        if (mainStreamUrl.startsWith("rtsp://"))
            return mainStreamUrl
        if (mainRtspInput.text.startsWith("rtsp://"))
            return mainRtspInput.text
        return buildMainFromIp()
    }

    function getSubUrl() {
        if (subStreamUrl.startsWith("rtsp://"))
            return subStreamUrl
        if (subRtspInput.text.startsWith("rtsp://"))
            return subRtspInput.text
        return buildSubFromIp()
    }
}
