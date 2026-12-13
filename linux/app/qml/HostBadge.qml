import QtQuick

// Neutral host badge: raised background, muted text (never a colour per host). `stale`: an offline mark first.
Rectangle {
    id: b
    property string host
    property bool stale: false
    property color fill: Theme.muted
    radius: 5
    color: fill
    implicitWidth: row.implicitWidth + Theme.s(14)
    implicitHeight: row.implicitHeight + Theme.s(2)
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s(4)
        PIcon { visible: b.stale; name: "wifi-slash"; size: 12; color: Theme.failed; anchors.verticalCenter: parent.verticalCenter }
        Text {
            text: b.host
            font.family: Theme.family; font.pixelSize: Theme.fs(12)
            color: Theme.mutedForeground
        }
    }
}
