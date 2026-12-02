import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import PxOpen 1.0

Rectangle {
    id: root
    objectName: "StartupPage"
    anchors.fill: parent
    color: "black"

    property var discovery: null
    property var frigateRef: null

    property var servers: []
    ListModel { id: serverModel }

    property string manualServerIp: ""
    property int manualModulePort: 7001
    property int manualApiPort: 5000
    property bool manualHttps: false
    property string manualUsername: ""
    property string manualPassword: ""

    property bool serverAssigned: false

    signal serverSelected(string name, string ip, int apiPort, int modulePort, bool apiHttps)

    onDiscoveryChanged: {
        if (!discovery)
            return

        servers = []
        serverModel.clear()
    }

    Connections {
        target: discovery

        function onServerFound(name, address, port, container, systemId, moduleId, type, version) {
            if (root.serverAssigned)
                return

            for (var i = 0; i < servers.length; i++) {
                var s = servers[i]
                if (s.address === address && s.port === port)
                    return
            }

            servers.push({ name: name, address: address, port: port, container: container, version: version || "" })

            serverModel.append({
                "name": name,
                "address": address,
                "port": port,
                "container": container,
                "version": version || ""
            })
        }
    }

    function validServerAddress(value) {
        var addr = ("" + (value || "")).trim()
        if (addr.length === 0 || /\s/.test(addr))
            return false
        return /^[A-Za-z0-9_.:-]+$/.test(addr)
    }

    function connectToServer(address, modulePort, username, password, apiPortArg, httpsArg) {
        var addr = ("" + (address || "")).trim()
        if (!validServerAddress(addr))
            return false

        var port = parseInt(modulePort, 10)
        if (!isFinite(port) || port < 1 || port > 65535)
            port = 7001

        var apiPort = parseInt(apiPortArg, 10)
        if (!isFinite(apiPort) || apiPort < 1 || apiPort > 65535)
            apiPort = 5000
        var scheme = httpsArg ? "https" : "http"
        var apiUrl = scheme + "://" + addr + ":" + apiPort
        var moduleUrl = "http://" + addr + ":" + port

        if (!frigateRef)
            return false

        if (typeof frigateRef.stopAllStreams === "function")
            frigateRef.stopAllStreams()

        frigateRef.setHttpCredentials(username || "", password || "")
        frigateRef.setServerIp(addr)
        frigateRef.setServer(apiUrl)
        frigateRef.setModuleServer(moduleUrl)

        frigateRef.loadModuleInformation()
        frigateRef.loadCameras()

        // Use the name broadcast by the server module (config.json
        // "system_name") instead of a generic label. Fall back to the address
        // for servers added manually that were never discovered.
        var discoveredName = ""
        for (var i = 0; i < servers.length; i++) {
            if (servers[i].address === addr) {
                discoveredName = servers[i].name || ""
                break
            }
        }
        if (discoveredName === "")
            discoveredName = "Frigate (" + addr + ")"

        root.serverSelected(discoveredName, addr, apiPort, port, !!httpsArg)
        return true
    }

    Column {
        spacing: 20
        width: 440
        anchors.centerIn: parent

        Text {
            width: parent.width
            text: "Discovered Servers"
            font.pixelSize: 26
            color: "white"
            horizontalAlignment: Text.AlignHCenter
            anchors.horizontalCenter: parent.horizontalCenter
        }

        ListView {
            width: parent.width
            height: 320
            spacing: 10
            clip: true
            model: serverModel

            delegate: Rectangle {
                width: ListView.view.width
                height: cardColumn.height + 24
                radius: 8
                color: "#0F355C"
                border.color: "#1A4A7A"

                Row {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 14

                    Image {
                        source: "qrc:/app/assets/icons/nx/server.svg"
                        width: 32
                        height: 32
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        id: cardColumn
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3

                        Text {
                            text: name
                            color: "white"
                            font.pixelSize: 18
                            font.bold: true
                        }

                        Text {
                            text: address + ":" + port
                            color: "#ccc"
                            font.pixelSize: 14
                        }

                        Text {
                            text: (version && version.length) ? ("Frigate " + version) : "Frigate (unknown)"
                            color: "#8cf"
                            font.pixelSize: 12
                        }

                        Text {
                            text: "Container: " + container
                            color: "#aaa"
                            font.pixelSize: 12
                            visible: container && container.length > 0
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.serverAssigned)
                            return

                        root.serverAssigned = true
                        root.connectToServer(address, port)
                    }
                }
            }
        }

        Button {
            text: "Manual Add Server"
            width: parent.width
            onClicked: manualPopup.open()
        }
    }

    Popup {
        id: manualPopup
        modal: true
        focus: true
        width: 520
        height: 450
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        anchors.centerIn: parent

        background: Rectangle {
            color: NxStyle.surfaceAlt
            border.color: NxStyle.borderStrong
            border.width: 1
            radius: 6
        }

        onOpened: manualIpField.forceActiveFocus()

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 12

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 24

                Text {
                    anchors.centerIn: parent
                    text: "Manual Add Server"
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
                    opacity: manualCloseArea.containsMouse ? 1.0 : 0.55

                    MouseArea {
                        id: manualCloseArea
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: manualPopup.close()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: NxStyle.border
            }

            Text {
                id: manualStatus
                Layout.fillWidth: true
                text: ""
                color: NxStyle.offline
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    text: "Server IP"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                }
                TextField {
                    id: manualIpField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: manualPortField
                    KeyNavigation.backtab: manualConnectButton
                    placeholderText: "e.g. 10.0.0.5"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    text: root.manualServerIp
                    onTextChanged: root.manualServerIp = text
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
                    text: "Module Port"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                }
                TextField {
                    id: manualPortField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: manualApiPortField
                    KeyNavigation.backtab: manualIpField
                    placeholderText: "e.g. 8001"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    inputMethodHints: Qt.ImhDigitsOnly
                    text: root.manualModulePort > 0 ? root.manualModulePort.toString() : ""
                    onTextChanged: root.manualModulePort = parseInt(text) || 0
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
                    text: "Frigate API Port"
                    color: NxStyle.textMuted
                    font.pixelSize: 11
                    font.bold: true
                }
                TextField {
                    id: manualApiPortField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: manualHttpsBox
                    KeyNavigation.backtab: manualPortField
                    placeholderText: "e.g. 8971"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    inputMethodHints: Qt.ImhDigitsOnly
                    text: root.manualApiPort > 0 ? root.manualApiPort.toString() : ""
                    onTextChanged: root.manualApiPort = parseInt(text) || 0
                    background: Rectangle {
                        color: NxStyle.background
                        border.color: NxStyle.border
                        border.width: 1
                        radius: 2
                    }
                }
            }

            CheckBox {
                id: manualHttpsBox
                text: "Use HTTPS for Frigate API"
                checked: root.manualHttps
                onCheckedChanged: root.manualHttps = checked
                KeyNavigation.tab: manualUserField
                KeyNavigation.backtab: manualApiPortField
            }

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
                    id: manualUserField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: manualPassField
                    KeyNavigation.backtab: manualHttpsBox
                    placeholderText: "Username"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    text: root.manualUsername
                    onTextChanged: root.manualUsername = text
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
                    id: manualPassField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    KeyNavigation.tab: manualCancelButton
                    KeyNavigation.backtab: manualUserField
                    placeholderText: "Password"
                    placeholderTextColor: NxStyle.textMuted
                    color: NxStyle.text
                    selectedTextColor: NxStyle.text
                    selectionColor: NxStyle.accent
                    echoMode: TextInput.Password
                    text: root.manualPassword
                    onTextChanged: root.manualPassword = text
                    background: Rectangle {
                        color: NxStyle.background
                        border.color: NxStyle.border
                        border.width: 1
                        radius: 2
                    }
                }
            }

            Item { Layout.fillHeight: true }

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
                    id: manualCancelButton
                    text: "Cancel"
                    Layout.preferredWidth: 90
                    Layout.preferredHeight: 30
                    KeyNavigation.tab: manualConnectButton
                    KeyNavigation.backtab: manualPassField
                    onClicked: manualPopup.close()
                }

                Button {
                    id: manualConnectButton
                    text: "Connect"
                    Layout.preferredWidth: 90
                    Layout.preferredHeight: 30
                    KeyNavigation.tab: manualIpField
                    KeyNavigation.backtab: manualCancelButton
                    onClicked: {
                        var ok = root.connectToServer(
                            manualIpField.text,
                            parseInt(manualPortField.text) || 8001,
                            manualUserField.text,
                            manualPassField.text,
                            parseInt(manualApiPortField.text) || 5000,
                            manualHttpsBox.checked
                        )
                        if (!ok) {
                            manualStatus.text = "Enter a valid server IP or hostname (no spaces)"
                            manualStatus.color = NxStyle.offline
                            return
                        }

                        root.serverAssigned = true
                        manualStatus.text = "Connecting..."
                        manualStatus.color = NxStyle.accentHover
                        manualPopup.close()
                    }
                }
            }
        }
    }
}