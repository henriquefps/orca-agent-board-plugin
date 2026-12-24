import QtQuick
import AgentBoard.Native

// The quiet mark of a project or bot that is in no profile (the engine's `noProfile`): a click offers the profiles.
Item {
    id: m
    property string memberKey
    property bool on: false
    visible: on
    implicitWidth: Theme.s(20); implicitHeight: Theme.s(20)
    Rectangle { anchors.fill: parent; radius: 6; color: area.containsMouse || menu.visible ? Theme.muted : "transparent" }
    PIcon { anchors.centerIn: parent; name: "folder-dashed"; size: 14; color: area.containsMouse ? Theme.foreground : Theme.mutedForeground }
    Tip {
        id: area
        anchors.fill: parent
        text: S.t("In no profile. Click to put it in one.")
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: menu.popup(m, 0, m.height)
    }
    ProfilesMenu { id: menu; memberKey: m.memberKey }
    Accessible.role: Accessible.ButtonMenu
    Accessible.name: S.t("In no profile")
    Accessible.onPressAction: menu.popup(m, 0, m.height)
}
