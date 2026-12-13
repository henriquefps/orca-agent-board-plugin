import QtQuick

// A quiet text button in the meta style ("Collapse all", "Show 3 more", "updated 2m"), with an optional caret or icon.
Item {
    id: q
    property string text
    property string icon
    property real iconSize: 12
    property string tip
    property bool underlineOnHover: false
    signal clicked()
    implicitWidth: row.implicitWidth
    implicitHeight: Math.max(row.implicitHeight, Theme.s(20))
    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s(4)
        PIcon { visible: q.icon.length > 0; name: q.icon; size: q.iconSize; color: label.color; anchors.verticalCenter: parent.verticalCenter }
        Text {
            id: label
            text: q.text
            font.family: Theme.family; font.pixelSize: Theme.fs(12)
            font.underline: q.underlineOnHover && area.containsMouse
            color: area.containsMouse ? Theme.foreground : Theme.mutedForeground
        }
    }
    Tip {
        id: area
        anchors.fill: parent
        text: q.tip
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: q.clicked()
    }
}
