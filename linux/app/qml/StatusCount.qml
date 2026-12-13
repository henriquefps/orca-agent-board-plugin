import QtQuick

// "2 [icon]": how many agents of a group are in one state (static icons). `runs`: waiting shows an hourglass.
Item {
    id: c
    property var count: ({})
    property bool runs: false
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    Row {
        id: row
        spacing: Theme.s(3)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: c.count.count
            font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
            color: Theme.tint(c.count.status)
        }
        PIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: c.runs && c.count.status === "waiting" ? "hourglass-medium" : Theme.statusIcon(c.count.status)
            size: 14
            color: Theme.tint(c.count.status)
        }
    }
    Tip { anchors.fill: parent; text: c.count.label || "" }
}
