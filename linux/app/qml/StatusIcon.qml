import QtQuick

// A card's status icon in its colour, in a 20 x 20 box; working spins.
Item {
    property string status: "done"
    property real size: 16
    implicitWidth: Theme.s(20)
    implicitHeight: Theme.s(20)
    PIcon {
        anchors.centerIn: parent
        name: Theme.statusIcon(parent.status)
        size: parent.size
        color: Theme.tint(parent.status)
        spinning: parent.status === "working"
    }
}
