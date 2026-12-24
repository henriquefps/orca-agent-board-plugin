import QtQuick
import AgentBoard.Native

// A filter pill: its icon and its count (or Recent's period); the name in a floating label on hover. On, it is filled;
// off, outlined with the icon in its status colour. Recent's right-click picks the period.
Item {
    id: p
    property var pill: ({})
    property var periods: []
    readonly property bool on: !!pill.on
    readonly property bool hasText: pill.count !== undefined || pill.text !== undefined
    readonly property var look: ({
        needsMe: ["hand-palm", Theme.waiting], running: ["circle-notch", Theme.working], unread: ["bell-simple", Theme.unread],
        review: ["eye", Theme.unread], main: ["house", Theme.mutedForeground], recent: ["clock", Theme.mutedForeground],
        hideChildren: ["git-branch", Theme.mutedForeground], hideIdle: ["moon", Theme.mutedForeground],
        hideBotHomes: ["robot", Theme.mutedForeground]
    })[pill.key] || ["circle-dashed", Theme.mutedForeground]
    implicitWidth: Math.max(Theme.s(Theme.controlHeight), row.implicitWidth + Theme.s(hasText ? 20 : 14))
    implicitHeight: Theme.s(Theme.controlHeight)

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: p.on ? Theme.primary : area.containsMouse ? Theme.accent : "transparent"
        border.color: p.on ? "transparent" : Theme.input
        border.width: 1
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s(5)
        PIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: p.look[0]
            size: 14
            color: p.on ? Theme.primaryForeground : p.look[1]
            slashed: !!p.pill.slashed
            slashGap: p.on ? Theme.primary : area.containsMouse ? Theme.accent : Theme.background
        }
        Text {
            visible: p.pill.count !== undefined
            anchors.verticalCenter: parent.verticalCenter
            text: p.pill.count !== undefined ? p.pill.count : ""
            font.family: Theme.mono; font.pixelSize: Theme.fs(12)
            color: p.on ? Theme.primaryForeground : Theme.mutedForeground
        }
        Text {
            visible: p.pill.text !== undefined
            anchors.verticalCenter: parent.verticalCenter
            text: p.pill.text || ""
            font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: p.on ? Font.Medium : Font.Normal
            color: p.on ? Theme.primaryForeground : Theme.foreground
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (e) => {
            if (e.button === Qt.RightButton && p.pill.key === "recent") periodMenu.popup()
            else if (e.button === Qt.LeftButton) Board.send("board.togglePill", {key: p.pill.key})
        }
    }
    HoverLabel {
        title: p.pill.label || ""
        detail: p.pill.detail || ""
        shown: area.containsMouse && !periodMenu.visible
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height + Theme.s(6)
    }
    PeriodMenu { id: periodMenu; periods: p.periods; current: parseInt(p.pill.text || "0") }

    Accessible.role: Accessible.CheckBox
    Accessible.name: [p.pill.label, p.pill.count, p.pill.text].filter(x => x !== undefined).join(", ")
    Accessible.checked: p.on
}
