import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15

ApplicationWindow {
    id: popupRoot
    objectName: "ConfigEditorPopup"

    width: 900
    height: 700
    title: "Configuration"
    color: "#111111"

    signal closeRequested()

    property var mainWindow
    property var popupManager
    property var frigateRef
    property string initialTab: "frigate"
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

    Component.onCompleted: {
        tabBar.currentIndex = initialTab === "go2rtc" ? 1 : (initialTab === "users" ? 2 : 0)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        TabBar {
            id: tabBar
            Layout.fillWidth: true
            TabButton { text: "Frigate config" }
            TabButton { text: "go2rtc config" }
            TabButton { text: "Users" }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: tabBar.currentIndex

            ConfigEditorTab {
                configType: "frigate"
                frigateRef: popupRoot.frigateRef
            }
            ConfigEditorTab {
                configType: "go2rtc"
                frigateRef: popupRoot.frigateRef
            }
            UsersTab {
                frigateRef: popupRoot.frigateRef
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Button {
                text: "Close"
                onClicked: {
                    if (popupManager && popupManager.closePopup)
                        popupManager.closePopup()
                    closeRequested()
                }
            }
        }
    }
}
