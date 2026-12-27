import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15

ApplicationWindow {
    id: editPopup
    objectName: "EditCameraPopup"

    width: 480
    height: 570
    title: "Edit Camera"
    color: "#202020"

    signal closeRequested()

    property var mainWindow
    property var frigateRef: null
    property var popupManager: null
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

    property string cameraId: ""
    property string cameraName: ""
    property string rtspUrl: ""
    property string mainUrl: ""
    property string subUrl: ""
    property string username: ""
    property string password: ""
    property bool configApplied: false

    Component.onCompleted: {
        nameField.text = cameraName

        // Keep the user:pass@ prefix in the URL, as ONVIF provides it.
        var main = mainUrl || rtspUrl || ""
        var sub = subUrl || rtspUrl || ""
        mainRtspField.text = main
        subRtspField.text = sub

        // Prefer the credentials embedded in the config URL — the camera list
        // can carry stale/placeholder values. Treat literal "*" as missing.
        var creds = parseRtspCredentials(main || sub || "")
        var initialUser = creds.user && creds.user !== "*" ? creds.user : username
        var initialPass = creds.pass && creds.pass !== "*" ? creds.pass : password
        if (initialUser === "*") initialUser = ""
        if (initialPass === "*") initialPass = ""
        userField.text = initialUser
        passField.text = initialPass

        // Auto-fill IP field if a URL contains a host
        var source = main || sub || rtspUrl || ""
        if (source.indexOf("rtsp://") === 0) {
            var withoutPrefix = source.split("rtsp://")[1]
            var hostPart = withoutPrefix.indexOf("@") >= 0
                ? withoutPrefix.split("@")[1]
                : withoutPrefix
            ipField.text = hostPart.split("/")[0]
        }

        // Frigate's /api/config redacts credentials to *:*. The module
        // server reads the real config file, so use that instead.
        if (frigateRef && typeof frigateRef.loadFrigateConfig === "function")
            frigateRef.loadFrigateConfig()
    }

    Item {
        id: container
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            Text {
                text: "Edit Camera"
                font.pixelSize: 24
                font.bold: true
                color: "white"
            }

            TextField {
                id: nameField
                Layout.fillWidth: true
                placeholderText: "Camera Name"
                onTextChanged: editPopup.cameraName = text
            }

            TextField {
                id: ipField
                Layout.fillWidth: true
                placeholderText: "Camera IP address"
                onTextChanged: {
                    if (!mainRtspField.text.startsWith("rtsp://"))
                        mainRtspField.text = buildMainFromIp()
                    if (!subRtspField.text.startsWith("rtsp://"))
                        subRtspField.text = buildSubFromIp()
                }
            }

            TextField {
                id: mainRtspField
                Layout.fillWidth: true
                placeholderText: "Main RTSP (Channels/101)"
                onTextChanged: editPopup.mainUrl = text
            }

            TextField {
                id: subRtspField
                Layout.fillWidth: true
                placeholderText: "Sub RTSP (Channels/102)"
                onTextChanged: editPopup.subUrl = text
            }

            TextField {
                id: userField
                Layout.fillWidth: true
                placeholderText: "Username"
                onTextChanged: {
                    editPopup.username = text
                    updateUrlCredentials(mainRtspField)
                    updateUrlCredentials(subRtspField)
                    if (!mainRtspField.text.startsWith("rtsp://"))
                        mainRtspField.text = buildMainFromIp()
                    if (!subRtspField.text.startsWith("rtsp://"))
                        subRtspField.text = buildSubFromIp()
                }
            }

            TextField {
                id: passField
                Layout.fillWidth: true
                placeholderText: "Password"
                echoMode: TextInput.Password
                onTextChanged: {
                    editPopup.password = text
                    updateUrlCredentials(mainRtspField)
                    updateUrlCredentials(subRtspField)
                    if (!mainRtspField.text.startsWith("rtsp://"))
                        mainRtspField.text = buildMainFromIp()
                    if (!subRtspField.text.startsWith("rtsp://"))
                        subRtspField.text = buildSubFromIp()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Button {
                    text: "Discover ONVIF"
                    Layout.fillWidth: true
                    onClicked: onvifLoader.active = true
                }

                Button {
                    text: "Test RTSP"
                    Layout.fillWidth: true
                    onClicked: {
                        let url = getFinalMainUrl()
                        rtspStatus.text = "Testing: " + url
                        rtspStatus.color = "yellow"
                        frigateRef.testRtsp(url)
                    }
                }
            }

            Text {
                id: rtspStatus
                Layout.fillWidth: true
                text: ""
                color: "white"
                font.pixelSize: 14
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Button {
                    text: "Save"
                    Layout.fillWidth: true
                    onClicked: {
                        frigateRef.editCamera(
                            editPopup.cameraId,
                            getFinalMainUrl(),
                            getFinalSubUrl()
                        )
                    }
                }

                Button {
                    text: "Cancel"
                    Layout.fillWidth: true
                    onClicked: closeRequested()
                }
            }
        }
    }

    Loader {
        id: onvifLoader
        active: false
        anchors.fill: parent
        z: 1000000
        source: "qrc:/app/resources/qml/components/popups/OnvifDiscoveryPopup.qml"

        onLoaded: {
            item.frigateRef = editPopup.frigateRef
            item.mainWindow = editPopup.mainWindow
            // OnvifDiscoveryPopup writes straight into the target popup's
            // fields using the AddCameraPopup names, including main + sub.
            item.addCameraPopupRef = {
                ipInput: ipField,
                userInput: userField,
                passInput: passField,
                mainRtspInput: mainRtspField,
                subRtspInput: subRtspField,
                rtspField: mainRtspField
            }

            item.closeRequested.connect(function() {
                onvifLoader.active = false
            })
        }
    }

    Connections {
        target: frigateRef

        function onRtspTestResult(ok, message) {
            rtspStatus.text = message
            rtspStatus.color = ok ? "#66CC66" : "red"
        }

        function onCameraEditResult(ok, message) {
            if (ok)
                closeRequested()
            else {
                rtspStatus.text = message
                rtspStatus.color = "red"
            }
        }

        function onFrigateConfigLoaded(ok, content, path, message) {
            if (ok && !configApplied) {
                configApplied = true
                applyConfigCamera(content)
            }
        }

    }

    function applyConfigCamera(content) {
        if (!content || cameraId.length === 0)
            return

        var lines = ("" + content).split(/\r?\n/)
        var paths = []
        var inCamera = false

        for (var i = 0; i < lines.length; i++) {
            var raw = lines[i]
            var trimmed = raw.replace(/^\s+/, "")
            var indent = raw.length - trimmed.length

            if (!inCamera) {
                if (indent === 2 && trimmed === cameraId + ":")
                    inCamera = true
                continue
            }
            if (indent <= 2 && trimmed.length > 0)
                break

            var m = trimmed.match(/^-?\s*path:\s*(rtsp:\/\/\S+)/)
            if (m)
                paths.push(m[1])
        }

        if (paths.length === 0)
            return

        // add_camera writes detect/sub first, record/main second.
        var sub = paths[0]
        var main = paths.length > 1 ? paths[1] : paths[0]
        mainRtspField.text = main
        subRtspField.text = sub

        var creds = parseRtspCredentials(main)
        if (creds.user)
            userField.text = creds.user
        if (creds.pass)
            passField.text = creds.pass

        var host = hostFromRtsp(main)
        if (host)
            ipField.text = host
    }

    function hostFromRtsp(url) {
        if (!url || url.indexOf("rtsp://") !== 0)
            return ""
        var rest = url.substring(7)
        var at = rest.indexOf("@")
        if (at >= 0)
            rest = rest.substring(at + 1)
        return rest.split("/")[0]
    }

    function parseRtspCredentials(url) {
        if (!url || url.indexOf("rtsp://") !== 0)
            return { user: "", pass: "" }
        var after = url.substring(7)
        var at = after.indexOf("@")
        if (at < 0)
            return { user: "", pass: "" }
        var auth = after.substring(0, at)
        var colon = auth.indexOf(":")
        if (colon < 0)
            return { user: "", pass: "" }
        return {
            user: auth.substring(0, colon),
            pass: auth.substring(colon + 1)
        }
    }

    function authPrefix() {
        if (userField.text.length > 0 && passField.text.length > 0)
            return userField.text + ":" + passField.text + "@"
        return ""
    }

    function updateUrlCredentials(field) {
        // Keep the credentials shown in the URL in sync with the fields.
        if (userField.text.length === 0 || passField.text.length === 0)
            return
        var text = field.text
        if (text.indexOf("rtsp://") !== 0)
            return
        var rest = text.substring(7)
        var at = rest.indexOf("@")
        if (at >= 0)
            rest = rest.substring(at + 1)
        var updated = "rtsp://" + authPrefix() + rest
        if (updated !== text)
            field.text = updated
    }

    function buildMainFromIp() {
        if (ipField.text.length === 0)
            return ""
        return "rtsp://" + authPrefix() + ipField.text +
               ":554/Streaming/Channels/101?transportmode=unicast&profile=Profile_1"
    }

    function buildSubFromIp() {
        if (ipField.text.length === 0)
            return ""
        return "rtsp://" + authPrefix() + ipField.text +
               ":554/Streaming/Channels/102?transportmode=unicast&profile=Profile_1"
    }

    function getFinalMainUrl() {
        if (editPopup.mainUrl.startsWith("rtsp://"))
            return editPopup.mainUrl
        if (mainRtspField.text.startsWith("rtsp://"))
            return mainRtspField.text
        return buildMainFromIp()
    }

    function getFinalSubUrl() {
        if (editPopup.subUrl.startsWith("rtsp://"))
            return editPopup.subUrl
        if (subRtspField.text.startsWith("rtsp://"))
            return subRtspField.text
        return buildSubFromIp()
    }
}
