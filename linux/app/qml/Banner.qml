import QtQuick

Rectangle {
    property alias text: label.text
    property color tone: Theme.waiting
    radius: Theme.radiusControl
    color: Theme.card
    border.color: Theme.border
    border.width: 1
    implicitHeight: label.implicitHeight + Theme.s(20)
    Text {
        id: label
        anchors.fill: parent
        anchors.leftMargin: Theme.s(14); anchors.rightMargin: Theme.s(14)
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
        font.family: Theme.family; font.pixelSize: Theme.fs(12)
        color: parent.tone
    }
}
