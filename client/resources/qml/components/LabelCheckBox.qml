import QtQuick 2.15

Rectangle {
    id: root
    property string labelText: ""
    property bool checked: true
    property color accentColor: "#6A8AFF"
    signal toggled()

    width: checkText.implicitWidth + 38
    height: 24
    radius: 6
    color: root.checked ? "#2B344C" : "#24242A"
    border.color: root.checked ? "#4E669F" : "#3A3A44"
    border.width: 1

    Rectangle {
        id: checkBox
        anchors.left: parent.left
        anchors.leftMargin: 7
        anchors.verticalCenter: parent.verticalCenter
        width: 14
        height: 14
        radius: 3
        color: root.checked ? root.accentColor : "transparent"
        border.color: root.checked ? root.accentColor : "#666672"
        border.width: 1

        Text {
            anchors.centerIn: parent
            text: "✓"
            color: "#FFFFFF"
            font.pixelSize: 10
            font.bold: true
            visible: root.checked
        }
    }

    Text {
        id: checkText
        anchors.left: checkBox.right
        anchors.leftMargin: 6
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: root.labelText
        color: root.checked ? "#EDEDF2" : "#9A9AA6"
        font.pixelSize: 11
        elide: Text.ElideRight
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }
}
