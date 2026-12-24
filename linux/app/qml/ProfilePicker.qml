import QtQuick
import QtQuick.Controls as QQC2
import AgentBoard.Native

// "All ▾" or the active profile's name, where the title was: picks the profile the board shows.
Item {
    id: pp
    signal editProfiles()
    implicitWidth: row.implicitWidth + Theme.s(16)
    implicitHeight: Theme.s(Theme.controlHeight)
    Rectangle { anchors.fill: parent; radius: 8; color: area.containsMouse || menu.visible ? Theme.muted : "transparent" }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s(6)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: (Board.profiles.activeName || Board.header.profile && Board.header.profile.title) || S.t("All")
            font.family: Theme.family; font.pixelSize: Theme.fs(16); font.weight: Font.DemiBold
            color: Theme.foreground
            elide: Text.ElideRight
            width: Math.min(implicitWidth, Theme.s(220))
        }
        PIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "caret-down"; size: 12
            color: area.containsMouse ? Theme.foreground : Theme.mutedForeground
        }
    }
    Tip {
        id: area
        anchors.fill: parent
        text: S.t("Profile: which projects the board shows")
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: menu.popup(pp, 0, pp.height + 4)
    }
    QQC2.Menu {
        id: menu
        QQC2.MenuItem {
            text: S.t("All")
            checkable: true
            checked: !Board.profiles.active
            onTriggered: Board.send("profiles.set", {profile: ""})
        }
        Repeater {
            model: Board.profiles.list || []
            delegate: QQC2.MenuItem {
                required property var modelData
                required property int index
                text: modelData.name + (index < 9 ? "\t" + "Ctrl+" + (index + 1) : "")
                checkable: true
                checked: Board.profiles.active === modelData.id
                onTriggered: Board.send("profiles.set", {profile: modelData.id})
            }
        }
        QQC2.MenuItem {
            visible: (Board.profiles.unfiled || 0) > 0; height: visible ? implicitHeight : 0
            text: S.t("No profile · %d", [Board.profiles.unfiled || 0])
            checkable: true
            checked: Board.profiles.active === "no-profile"
            onTriggered: Board.send("profiles.set", {profile: "no-profile"})
        }
        QQC2.MenuSeparator {}
        QQC2.MenuItem { text: S.t("Edit profiles…"); onTriggered: pp.editProfiles() }
    }
    Accessible.role: Accessible.ButtonMenu
    Accessible.name: S.t("Profile: %@", [Board.profiles.activeName || S.t("All")])
}
