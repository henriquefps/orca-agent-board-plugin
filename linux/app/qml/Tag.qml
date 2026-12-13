import QtQuick

Rectangle {
    property alias text: label.text
    radius: 5
    color: "transparent"
    border.color: Theme.border
    border.width: 1
    implicitWidth: label.implicitWidth + Theme.s(12)
    implicitHeight: label.implicitHeight + Theme.s(2)
    Text {
        id: label
        anchors.centerIn: parent
        font.family: Theme.family; font.pixelSize: Theme.fs(12)
        color: Theme.mutedForeground
    }
}
