import QtQuick

// A small floating label under a header control while the pointer is on it, at once and over what is below.
Rectangle {
    id: l
    property string title
    property string detail
    property bool shown: false
    visible: opacity > 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 90 } }
    z: 100
    radius: 6
    color: Theme.card
    border.color: Theme.input
    border.width: 1
    width: col.implicitWidth + Theme.s(16)
    height: col.implicitHeight + Theme.s(8)
    Column {
        id: col
        anchors.centerIn: parent
        spacing: Theme.s(2)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: l.title
            font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
            color: Theme.foreground
        }
        Text {
            visible: l.detail.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            text: l.detail
            font.family: Theme.family; font.pixelSize: Theme.fs(12)
            color: Theme.mutedForeground
        }
    }
}
