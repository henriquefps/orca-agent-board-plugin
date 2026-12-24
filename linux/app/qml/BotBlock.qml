import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// One bot in the Bots group: avatar, name, machine (counts while collapsed); its Home Chat first, then its other chats
// up to "Show N more".
Item {
    id: b
    property var item: ({})
    property var cards: null
    readonly property string stop: "group:" + (item.key || "")
    readonly property bool selected: Ui.selected === stop
    readonly property bool open: !!item.open
    function activate() { Ui.selected = stop; Board.send("board.setGroup", {key: item.key, open: !open}) }
    Component.onCompleted: Ui.register(stop, headBox)
    Component.onDestruction: Ui.unregister(stop, headBox)
    implicitHeight: col.implicitHeight
    opacity: item.stale ? 0.7 : 1

    ColumnLayout {
        id: col
        width: parent.width
        spacing: Theme.s(8)
        Item {
            id: headBox
            function activate() { b.activate() }
            Layout.fillWidth: true
            implicitHeight: head.implicitHeight + Theme.s(8)
            Rectangle {
                anchors.fill: parent
                radius: 8
                color: area.containsMouse || b.selected ? Theme.muted : "transparent"
                border.width: b.selected ? 1.5 : 0
                border.color: Qt.alpha(Theme.primary, 0.55)
            }
            RowLayout {
                id: head
                anchors.fill: parent
                anchors.leftMargin: Theme.s(6); anchors.rightMargin: Theme.s(6) + (mark.visible ? mark.width + Theme.s(6) : 0)
                spacing: Theme.s(8)
                PIcon { name: b.open ? "caret-down" : "caret-right"; size: 12 }
                Avatar { avatar: b.item.avatar || ({}); size: 24 }
                Rectangle { visible: !!b.item.unread; width: Theme.s(8); height: width; radius: width / 2; color: Theme.unread }
                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                    Layout.preferredWidth: Math.ceil(implicitWidth) + 1
                    text: b.item.name || ""
                    elide: Text.ElideRight
                    font.family: Theme.family; font.pixelSize: Theme.fs(13); font.weight: Font.Medium
                    color: Theme.foreground
                }
                HostBadge { host: b.item.host || ""; stale: !!b.item.stale }
                Item { Layout.fillWidth: true }
                Row {
                    visible: (b.item.counts || []).length > 0
                    spacing: Theme.s(6)
                    Repeater { model: b.item.counts || []; delegate: StatusCount { required property var modelData; count: modelData } }
                }
                Text { text: b.item.time || ""; font.family: Theme.mono; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground }
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (e) => { if (e.button === Qt.RightButton) menu.popup(); else b.activate() }
                QQC2.ToolTip.visible: containsMouse
                QQC2.ToolTip.text: b.item.tooltip || ""
                QQC2.ToolTip.delay: 800
            }
            NoProfileMark {
                id: mark
                anchors.right: parent.right; anchors.rightMargin: Theme.s(6); anchors.verticalCenter: parent.verticalCenter
                on: !!b.item.noProfile; memberKey: b.item.profileKey || ""
            }
            QQC2.Menu {
                id: menu
                QQC2.MenuItem { text: S.t("Open in Orca"); icon.name: "go-jump"; onTriggered: Ui.openAgent(b.item.workspaceId, "") }
                QQC2.MenuItem {
                    visible: !!b.item.canMarkRead; height: visible ? implicitHeight : 0
                    text: S.t("Mark workspace as read")
                    onTriggered: Board.send("agent.markRead", {workspaceId: b.item.workspaceId})
                }
                QQC2.MenuItem {
                    visible: !!b.item.path; height: visible ? implicitHeight : 0
                    text: S.t("Copy workspace path"); icon.name: "edit-copy-path"
                    onTriggered: Ui.copy(b.item.path, S.t("workspace path"))
                }
                ProfilesMenu { id: pm; memberKey: b.item.profileKey || "" }
                Component.onCompleted: if ((Board.profiles.list || []).length === 0) removeMenu(pm)
            }
        }
        Text {
            visible: b.open && !!b.item.empty
            Layout.leftMargin: Theme.s(6)
            text: b.item.empty || ""
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
        }
        Repeater {
            model: b.open ? b.cards : null
            delegate: Card { Layout.fillWidth: true; profileKey: b.item.profileKey || "" }
        }
        QuietButton {
            visible: !!b.item.more
            Layout.leftMargin: Theme.s(6)
            icon: b.item.more && b.item.more.expanded ? "caret-down" : "caret-right"
            text: b.item.more ? b.item.more.text : ""
            onClicked: Board.send("board.toggleBot", {key: b.item.expandKey})
        }
    }
}
