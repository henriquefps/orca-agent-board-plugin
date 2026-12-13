import QtQuick
import QtQuick.Controls as QQC2
import AgentBoard.Native

// `● 3`: every machine's health in one dot, and the host picker (All machines, or one machine).
Item {
    id: chip
    readonly property var m: Board.header.machines || ({})
    function dot(tone) {
        return tone === "ok" || tone === "online" ? Theme.passing : tone === "warning" ? Theme.working
             : tone === "degraded" ? Theme.waiting : tone === "error" || tone === "offline" ? Theme.failed
             : Qt.alpha(Theme.mutedForeground, 0.5)
    }
    implicitWidth: row.implicitWidth + Theme.s(20)
    implicitHeight: Theme.s(Theme.controlHeight)
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: chip.m.picked ? Theme.accent : area.containsMouse || menu.visible ? Theme.muted : "transparent"
        border.color: Theme.input
        border.width: 1
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s(6)
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.s(8); height: width; radius: width / 2
            color: chip.dot(chip.m.tone)
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: chip.m.text || ""
            font.family: chip.m.picked ? Theme.family : Theme.mono
            font.pixelSize: Theme.fs(12)
            font.weight: chip.m.picked ? Font.Medium : Font.Normal
            color: chip.m.picked || chip.m.tone !== "ok" ? Theme.foreground : Theme.mutedForeground
        }
    }
    Tip {
        id: area
        anchors.fill: parent
        text: chip.m.tooltip || ""
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: menu.popup(chip, 0, chip.height + 4)
    }
    QQC2.Menu {
        id: menu
        QQC2.MenuItem {
            text: S.t("All machines")
            checkable: true
            checked: !chip.m.picked
            onTriggered: Board.send("board.setHost", {host: ""})
        }
        QQC2.MenuSeparator {}
        Repeater {
            model: Board.machines.hosts || []
            delegate: QQC2.MenuItem {
                id: mi
                required property var modelData
                text: modelData.line
                checkable: true
                checked: !!modelData.picked
                onTriggered: Board.send("board.setHost", {host: modelData.label})
                // The machine's health dot in the menu's icon place.
                icon.source: "image://dot/" + chip.dot(modelData.state).toString().substring(1)
                icon.color: "transparent"
            }
        }
    }
    Accessible.role: Accessible.ButtonMenu
    Accessible.name: chip.m.picked ? S.t("Machine: %@", [chip.m.text]) : S.t("Machines: %@ online", [chip.m.text])
}
