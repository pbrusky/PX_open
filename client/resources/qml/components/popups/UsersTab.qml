import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Item {
    id: root

    property var frigateRef
    property var users: []
    property string statusText: ""

    function refresh() {
        if (!frigateRef || typeof frigateRef.loadUsers !== "function") {
            statusText = "No Frigate API"
            return
        }
        statusText = "Loading users…"
        frigateRef.loadUsers()
    }

    Component.onCompleted: refresh()

    Connections {
        target: frigateRef
        ignoreUnknownSignals: true

        function onUsersLoaded(list) {
            users = list || []
            statusText = users.length ? (users.length + " users") : "No users returned"
        }

        function onUserOperationResult(ok, message) {
            statusText = message || (ok ? "Done" : "Failed")
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        Text {
            text: "Frigate Users"
            color: "white"
            font.pixelSize: 18
            font.bold: true
        }

        Text {
            text: "Uses Frigate's unauthenticated internal API (port 5000). If your server is on 8971 with auth enabled, user management will be refused."
            color: "#f0c040"
            font.pixelSize: 12
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: usernameField
                Layout.preferredWidth: 180
                placeholderText: "Username"
            }
            TextField {
                id: passwordField
                Layout.preferredWidth: 200
                placeholderText: "Password (min 12 chars)"
                echoMode: TextInput.Password
            }
            ComboBox {
                id: roleCombo
                model: ["viewer", "admin"]
            }
            Button {
                text: "Add user"
                enabled: usernameField.text.trim() !== "" && passwordField.text.length >= 12
                onClicked: {
                    if (!frigateRef || typeof frigateRef.addUser !== "function")
                        return
                    frigateRef.addUser(usernameField.text.trim(), passwordField.text,
                                       roleCombo.currentText)
                    usernameField.text = ""
                    passwordField.text = ""
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 4
            color: "#1a1a1a"
            border.color: "#444444"
            border.width: 1

            ListView {
                id: userList
                anchors.fill: parent
                anchors.margins: 4
                clip: true
                model: root.users

                header: Row {
                    width: userList.width
                    height: 26
                    Rectangle {
                        width: 260; height: 26; color: "transparent"
                        Text { anchors.left: parent.left; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
                               text: "Username"; color: "#888888"; font.pixelSize: 12; font.bold: true }
                    }
                    Rectangle {
                        width: 120; height: 26; color: "transparent"
                        Text { anchors.centerIn: parent; text: "Role"; color: "#888888"; font.pixelSize: 12; font.bold: true }
                    }
                }

                delegate: Rectangle {
                    width: userList.width
                    height: 40
                    color: index % 2 === 0 ? "#202026" : "#18181e"

                    Row {
                        anchors.fill: parent
                        Rectangle {
                            width: 260; height: 40; color: "transparent"
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.username || ""
                                color: "white"
                                font.pixelSize: 13
                                elide: Text.ElideRight
                                width: parent.width - 12
                            }
                        }
                        Rectangle {
                            width: 120; height: 40; color: "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: modelData.role || ""
                                color: modelData.role === "admin" ? "#FFB74D" : "#81C784"
                                font.pixelSize: 13
                            }
                        }
                        Item { width: 20; height: 40 }
                        Button {
                            text: "Delete"
                            enabled: (modelData.username || "") !== "admin"
                            onClicked: {
                                if (frigateRef && typeof frigateRef.deleteUser === "function")
                                    frigateRef.deleteUser(modelData.username || "")
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: statusText
                color: "#9cdcfe"
                font.pixelSize: 12
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            Button {
                text: "Refresh"
                onClicked: root.refresh()
            }
        }
    }
}
