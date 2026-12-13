import QtQuick
import QtQuick.Controls as QQC2
import AgentBoard.Native

// A card's actions, one menu for the ⋯ button and the right-click: Reply…, Rename…, copy the Orca session id, mark
// the workspace read, copy its path, Profiles ▸.
QQC2.Menu {
    id: m
    property var card: ({})
    property string profileKey
    readonly property bool isChat: card.agentKind === "chat"
    signal reply()
    QQC2.MenuItem {
        text: S.t("Open in Orca")
        icon.name: "go-jump"
        onTriggered: Ui.openAgent(m.card.workspaceId, m.card.id)
    }
    QQC2.MenuSeparator {}
    QQC2.MenuItem {
        visible: !!m.card.canReply
        height: visible ? implicitHeight : 0
        text: S.t("Reply…") + "\tSpace"
        icon.name: "mail-reply-sender"
        onTriggered: m.reply()
    }
    QQC2.MenuItem {
        visible: m.isChat
        height: visible ? implicitHeight : 0
        text: S.t("Rename…")
        icon.name: "edit-rename"
        enabled: !!(m.card.rename && m.card.rename.available)
        onTriggered: Ui.renaming = m.card.id
    }
    QQC2.MenuItem {
        visible: m.isChat && !(m.card.rename && m.card.rename.available)
        height: visible ? implicitHeight : 0
        enabled: false
        text: m.card.rename ? m.card.rename.help : ""
    }
    QQC2.MenuItem {
        text: S.t("Copy Orca session id")
        icon.name: "edit-copy"
        enabled: !!m.card.sessionRef
        onTriggered: Ui.copy(m.card.sessionRef, m.card.sessionRef)
    }
    QQC2.MenuItem {
        visible: !!m.card.canMarkRead
        height: visible ? implicitHeight : 0
        text: S.t("Mark workspace as read")
        onTriggered: Board.send("agent.markRead", {workspaceId: m.card.workspaceId})
    }
    QQC2.MenuItem {
        visible: !!m.card.path
        height: visible ? implicitHeight : 0
        text: S.t("Copy workspace path")
        icon.name: "edit-copy-path"
        onTriggered: Ui.copy(m.card.path, S.t("workspace path"))
    }
    QQC2.MenuSeparator { visible: (Board.profiles.list || []).length > 0 && m.profileKey.length > 0 }
    ProfilesMenu { id: profilesMenu; memberKey: m.profileKey }
    Component.onCompleted: if ((Board.profiles.list || []).length === 0 || !m.profileKey) m.removeMenu(profilesMenu)
}
