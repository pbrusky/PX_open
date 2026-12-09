import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import PxOpen 1.0
import "qrc:/app/resources/qml/components"

Item {
    id: sidebar
    objectName: "Sidebar"

    property var frigateRef

    visible: isCameraPage
    width: isCameraPage ? (collapsed ? 0 : 260) : 0
    Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.InOutQuad } }
    height: parent ? parent.height : 900

    property bool isStartupPage: false
    property bool isCameraPage: false
    property bool collapsed: false

    signal cameraSelected(string cameraId)
    signal cameraFullscreenRequested(string cameraName)
    signal requestRemoveCamera(string cameraId)
    signal navigate(string page)
    signal cameraDropped(real x, real y, string cameraName)
    signal cameraHealthRequested()

    //
    // Reusable menu row
    //
    component MenuRow: Item {
        property string text: ""
        property bool hovered: false
        signal clicked()

        width: 220
        height: 46

        Rectangle {
            anchors.fill: parent
            radius: 4
            color: hovered ? NxStyle.accent : "transparent"
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 14
            text: parent.text
            color: parent.hovered ? "#FFFFFF" : "#E0E0E0"
            font.pixelSize: 16
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onEntered: parent.hovered = true
            onExited: parent.hovered = false
            onClicked: parent.clicked()
        }
    }

    //
    // Reusable separator
    //
    component MenuSep: Rectangle {
        width: 220
        height: 1
        color: "#444444"
    }

    property var cameraList: []
    property string selectedCameraId: ""
    property string serverName: ""
    property string systemId: ""

    function treeServerKey() {
        if (systemId && systemId.length)
            return "sys_" + systemId
        var name = (serverName && serverName.length) ? serverName : "default"
        var ip = (frigateRef && frigateRef.serverIp
                  && ("" + frigateRef.serverIp).length)
                 ? ("" + frigateRef.serverIp) : ""
        return name + (ip ? "_" + ip : "")
    }

    // [{ name: "…", cameras: [...] }, ...] — filled from ServerView
    property var layoutList: []
    property string selectedLayoutName: ""

    readonly property var nx: NxStyle

    Rectangle {
        anchors.fill: parent
        color: nx.background
    }

    ColumnLayout {
        id: mainCol
        anchors.fill: parent
        anchors.margins: 8
        spacing: 8

        // Server title
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 28

            //
            // Server name context menu (Popup)
            //
            Popup {
                id: serverNameContextMenu
                x: caretButton.x + caretButton.width - width
                y: caretButton.y + caretButton.height
                width: 240
                height: serverMenuCol.height + 20
                padding: 10
                background: Rectangle {
                    color: "#2A2A2A"
                    border.color: "#444444"
                    border.width: 1
                    radius: 6
                }

                Column {
                    id: serverMenuCol
                    spacing: 4

                    MenuRow {
                        text: "Camera Health"
                        onClicked: { serverNameContextMenu.close(); sidebar.cameraHealthRequested() }
                    }
                    MenuRow {
                        text: "Add Camera"
                        onClicked: { serverNameContextMenu.close(); sidebar.navigate("addCamera") }
                    }
                    MenuRow {
                        text: "Edit Frigate Config"
                        onClicked: { serverNameContextMenu.close(); sidebar.navigate("editFrigateConfig") }
                    }
                    MenuRow {
                        text: "Edit go2rtc Config"
                        onClicked: { serverNameContextMenu.close(); sidebar.navigate("editGo2rtcConfig") }
                    }
                    MenuRow {
                        text: "Reload Cameras"
                        onClicked: { serverNameContextMenu.close(); sidebar.navigate("reloadCameras") }
                    }
                    MenuRow {
                        text: "Disconnect"
                        onClicked: { serverNameContextMenu.close(); sidebar.navigate("disconnect") }
                    }
                }
            }

            Rectangle {
                id: serverNameContainer
                anchors.fill: parent
                color: "transparent"
                Text {
                    anchors.left: parent.left
                    anchors.right: caretButton.left
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    text: serverName !== "" ? serverName : "No server"
                    color: nx.text
                    font.pixelSize: 16
                    elide: Text.ElideRight
                }

                Item {
                    id: caretButton
                    width: 22
                    height: 22
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter

                    Image {
                        anchors.centerIn: parent
                        width: 12
                        height: 12
                        source: "qrc:/app/assets/icons/nx/arrow-down.svg"
                        fillMode: Image.PreserveAspectFit
                        opacity: caretArea.containsMouse ? 1.0 : 0.7
                    }

                    MouseArea {
                        id: caretArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: serverNameContextMenu.open()
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onPressed: function(mouse) {
                        if (mouse.button === Qt.RightButton)
                            serverNameContextMenu.open()
                    }
                }
            }
        }

        // Camera tree with favorites, groups, and search
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 4

            CameraTree {
                id: cameraTree
                anchors.fill: parent
                frigateRef: sidebar.frigateRef
                cameraList: sidebar.cameraList
                serverKey: treeServerKey()
                legacyServerKey: (sidebar.frigateRef
                                  && sidebar.frigateRef.serverIp
                                  && ("" + sidebar.frigateRef.serverIp).length)
                                 ? ("" + sidebar.frigateRef.serverIp)
                                 : ""
                selectedCameraId: sidebar.selectedCameraId

                onCameraSelected: function(cameraId) {
                    sidebar.selectedCameraId = cameraId
                    sidebar.cameraSelected(cameraId)
                }
                onCameraFullscreenRequested: function(cameraName) {
                    sidebar.cameraFullscreenRequested(cameraName)
                }
                onRequestRemoveCamera: function(cameraId) {
                    sidebar.requestRemoveCamera(cameraId)
                }
                onNavigate: function(page) { sidebar.navigate(page) }
                onCameraDropped: function(x, y, cameraName) {
                    sidebar.cameraDropped(x, y, cameraName)
                }
            }
        }

        // Layouts header
        Text {
            Layout.fillWidth: true
            Layout.topMargin: 16
            text: "Layouts"
            color: nx.textMuted
            font.pixelSize: 14
            font.bold: true
        }

        // Layout list (or empty state)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 1

            //
            // Layout context menu (Popup)
            //
            Popup {
                id: layoutMenu
                property string layoutName: ""
                width: 240
                height: layoutMenuCol.height + 20
                padding: 10
                background: Rectangle {
                    color: "#2A2A2A"
                    border.color: "#444444"
                    border.width: 1
                    radius: 6
                }

                Column {
                    id: layoutMenuCol
                    spacing: 4

                    MenuRow {
                        text: "Load"
                        onClicked: {
                            layoutMenu.close()
                            sidebar.selectedLayoutName = layoutMenu.layoutName
                            sidebar.navigate("loadLayout:" + layoutMenu.layoutName)
                        }
                    }
                    MenuRow {
                        text: "Overwrite with current grid"
                        onClicked: {
                            layoutMenu.close()
                            sidebar.navigate("saveLayoutAs:" + layoutMenu.layoutName)
                        }
                    }
                    MenuRow {
                        text: "Delete"
                        onClicked: {
                            layoutMenu.close()
                            sidebar.navigate("deleteLayout:" + layoutMenu.layoutName)
                        }
                    }
                }
            }

            ListView {
                id: layoutListView
                anchors.fill: parent
                clip: true
                visible: sidebar.layoutList.length > 0
                model: sidebar.layoutList

                delegate: Rectangle {
                    id: layoutRow
                    width: layoutListView.width
                    height: 44
                    radius: 4
                    color: (modelData.name === sidebar.selectedLayoutName) ? nx.selected : nx.surfaceAlt

                    property string layoutName: modelData.name || ""

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        text: layoutRow.layoutName
                        color: nx.text
                        font.pixelSize: 17
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                layoutMenu.layoutName = layoutRow.layoutName
                                layoutMenu.x = layoutRow.x + mouse.x
                                layoutMenu.y = layoutRow.y + mouse.y
                                layoutMenu.open()
                                return
                            }
                            sidebar.selectedLayoutName = layoutRow.layoutName
                            sidebar.navigate("loadLayout:" + layoutRow.layoutName)
                        }
                    }
                }
            }

            // Empty state for layouts
            Text {
                anchors.centerIn: parent
                visible: sidebar.layoutList.length === 0
                text: "No layouts"
                color: nx.textMuted
                font.pixelSize: 13
            }
        }

        // Save as…
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            radius: 4
            color: saveAsBtn.containsMouse ? nx.surfaceHover : "#333333"
            border.color: nx.border
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: "Save layout as…"
                color: nx.text
                font.pixelSize: 12
            }
            MouseArea {
                id: saveAsBtn
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: saveAsDialog.open()
            }
        }
    }

    // Name dialog
    Popup {
        id: saveAsDialog
        modal: true
        anchors.centerIn: parent
        width: Math.min(240, sidebar.width - 16)
        height: 110
        padding: 12
        background: Rectangle {
            color: nx.surfaceAlt
            border.color: nx.border
            radius: 6
        }

        Column {
            anchors.fill: parent
            spacing: 10

            Text {
                text: "Layout name"
                color: "#CCC"
                font.pixelSize: 12
            }
            TextField {
                id: layoutNameField
                width: parent.width
                placeholderText: "e.g. Front only"
                color: nx.text
                selectedTextColor: nx.text
                selectionColor: NxStyle.accent
                background: Rectangle {
                    color: "#1A1A1A"
                    border.color: nx.border
                    radius: 3
                }
            }
            Row {
                spacing: 8
                anchors.right: parent.right
                Rectangle {
                    width: 70
                    height: 26
                    radius: 3
                    color: "#444"
                    Text { anchors.centerIn: parent; text: "Cancel"; color: nx.text; font.pixelSize: 12 }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: saveAsDialog.close()
                    }
                }
                Rectangle {
                    width: 70
                    height: 26
                    radius: 3
                    color: nx.accent
                    Text { anchors.centerIn: parent; text: "Save"; color: nx.text; font.pixelSize: 12 }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            var n = (layoutNameField.text || "").trim()
                            if (n.length) {
                                sidebar.navigate("saveLayoutAs:" + n)
                                sidebar.selectedLayoutName = n
                                layoutNameField.text = ""
                                saveAsDialog.close()
                            }
                        }
                    }
                }
            }
        }
        onOpened: layoutNameField.forceActiveFocus()
    }
}   