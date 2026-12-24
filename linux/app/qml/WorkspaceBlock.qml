import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// A workspace header with its agent cards (Projects and Tree). Tree indents children with a hairline.
Item {
    id: ws
    property var item: ({})
    property var cards: null
    readonly property int depth: item.depth || 0
    readonly property int indent: depth * Theme.s(18)
    implicitHeight: col.implicitHeight
    opacity: item.stale ? 0.7 : 1

    Rectangle {
        visible: ws.depth > 0
        x: ws.indent - Theme.s(9)
        width: 1
        height: parent.height
        color: Theme.border
    }

    ColumnLayout {
        id: col
        x: ws.indent
        width: parent.width - ws.indent
        spacing: Theme.s(8)

        Text {
            visible: !!ws.item.foreignParent
            text: ws.item.foreignParent || ""
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: head.implicitHeight + Theme.s(8)
            Rectangle { anchors.fill: parent; radius: 8; color: area.containsMouse ? Theme.muted : "transparent" }
            RowLayout {
                id: head
                anchors.fill: parent
                anchors.leftMargin: Theme.s(6); anchors.rightMargin: Theme.s(6) + (mark.visible ? mark.width + Theme.s(6) : 0)
                spacing: Theme.s(8)
                readonly property color fg: area.containsMouse ? Theme.foreground : Theme.mutedForeground
                Rectangle { visible: !!ws.item.unread; width: Theme.s(8); height: width; radius: width / 2; color: Theme.unread }
                PIcon { name: ws.item.icon === "bot" ? "folder" : ws.item.icon === "main" ? "house" : "git-branch"; size: 14; color: head.fg }
                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                    Layout.preferredWidth: Math.ceil(implicitWidth) + 1
                    text: ws.item.name || ""
                    elide: Text.ElideRight
                    font.family: Theme.mono; font.pixelSize: Theme.fs(12)
                    color: Theme.foreground
                }
                HostBadge { host: ws.item.host || ""; stale: !!ws.item.stale }
                Item { Layout.fillWidth: true }
                PrBadges { visible: list.length > 0; list: ws.item.prs || [] }
                Tag { visible: !!ws.item.kanban; text: ws.item.kanban || "" }
                PIcon { visible: !!ws.item.pinned; name: "push-pin"; size: 14; color: head.fg }
                Text { text: ws.item.time || ""; font.family: Theme.mono; font.pixelSize: Theme.fs(12); color: head.fg }
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (e) => {
                    if (e.button === Qt.RightButton) menu.popup()
                    else Ui.openAgent(ws.item.id, "")
                }
                QQC2.ToolTip.visible: containsMouse
                QQC2.ToolTip.text: ws.item.tooltip || ""
                QQC2.ToolTip.delay: 800
            }
            NoProfileMark {
                id: mark
                anchors.right: parent.right; anchors.rightMargin: Theme.s(6); anchors.verticalCenter: parent.verticalCenter
                on: !!ws.item.noProfile; memberKey: ws.item.profileKey || ""
            }
            QQC2.Menu {
                id: menu
                QQC2.MenuItem { text: S.t("Open in Orca"); icon.name: "go-jump"; onTriggered: Ui.openAgent(ws.item.id, "") }
                QQC2.MenuItem {
                    visible: !!ws.item.canMarkRead; height: visible ? implicitHeight : 0
                    text: S.t("Mark workspace as read")
                    onTriggered: Board.send("agent.markRead", {workspaceId: ws.item.id})
                }
                QQC2.MenuItem {
                    visible: !!ws.item.path; height: visible ? implicitHeight : 0
                    text: S.t("Copy workspace path"); icon.name: "edit-copy-path"
                    onTriggered: Ui.copy(ws.item.path, S.t("workspace path"))
                }
                QQC2.MenuSeparator { visible: !!ws.item.canClose; height: visible ? implicitHeight : 0 }
                QQC2.MenuItem {
                    visible: !!ws.item.canClose; height: visible ? implicitHeight : 0
                    text: S.t("Close worktree…"); icon.name: "edit-delete"
                    onTriggered: Board.send("close.open", {workspaceId: ws.item.id})
                }
                ProfilesMenu { id: pm; memberKey: ws.item.profileKey || "" }
                Component.onCompleted: if ((Board.profiles.list || []).length === 0) removeMenu(pm)
            }
        }
        Text {
            visible: !!ws.item.empty
            Layout.leftMargin: Theme.s(6)
            text: ws.item.empty || ""
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
        }
        Repeater {
            model: ws.cards
            delegate: Card {
                Layout.fillWidth: true
                profileKey: ws.item.profileKey || ""
            }
        }
    }
}
