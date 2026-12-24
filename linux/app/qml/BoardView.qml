import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// The board for the current view: banners, the count row, the pinned Bots group, then the cards, workspaces, groups
// or Runs the engine sends, updated in place. ↑/↓ (j/k) move the selection, Enter opens, Space replies to a chat, ←/→
// close or open a group, R marks a card's workspace read, F2 renames, Esc clears the selection. While a reply field has
// the keyboard every key goes to it.
QQC2.ScrollView {
    id: view
    readonly property var b: Board.board
    signal editProfiles()
    signal focusSearch()
    QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff
    contentWidth: availableWidth
    focus: true
    clip: true

    function move(delta) {
        const stops = b.stops || []
        if (stops.length === 0) return
        const i = stops.indexOf(Ui.selected)
        const next = i < 0 ? (delta > 0 ? 0 : stops.length - 1) : Math.max(0, Math.min(stops.length - 1, i + delta))
        Ui.select(stops[next])
    }
    function ensureVisible(it) {
        const flick = view.contentItem
        const p = it.mapToItem(content, 0, 0)
        const top = p.y - Theme.s(8), bottom = p.y + it.height + Theme.s(8)
        if (top < flick.contentY) flick.contentY = Math.max(0, top)
        else if (bottom > flick.contentY + flick.height) flick.contentY = Math.min(content.height - flick.height, bottom - flick.height)
    }
    Connections { target: Ui; function onScrollTo(it) { view.ensureVisible(it) } }

    Keys.onPressed: (e) => {
        const f = view.Window.activeFocusItem
        if (f && f.isReplyField) return
        const sel = Ui.selected
        const it = Ui.registry[sel]
        if (e.key === Qt.Key_Down || (e.key === Qt.Key_J && e.modifiers === Qt.NoModifier)) { move(1); e.accepted = true }
        else if (e.key === Qt.Key_Up || (e.key === Qt.Key_K && e.modifiers === Qt.NoModifier)) {
            if (sel === "" || (b.stops || []).indexOf(sel) === 0) { Ui.selected = ""; view.focusSearch() } else move(-1)
            e.accepted = true
        }
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && it) { it.activate(); e.accepted = true }
        else if ((e.key === Qt.Key_Left || e.key === Qt.Key_Right) && sel.startsWith("group:")) {
            Board.send("board.setGroup", {key: sel.substring(6), open: e.key === Qt.Key_Right}); e.accepted = true
        }
        else if (e.key === Qt.Key_R && e.modifiers === Qt.NoModifier && it && it.item && it.item.canMarkRead) {
            Board.send("agent.markRead", {workspaceId: it.item.workspaceId}); e.accepted = true
        }
        else if (e.key === Qt.Key_Space && e.modifiers === Qt.NoModifier && it && it.item && it.item.canReply) {
            Board.send("reply.open", {agentId: it.item.id}); e.accepted = true
        }
        else if (e.key === Qt.Key_F2 && it && it.item && it.item.rename && it.item.rename.available) { Ui.renaming = it.item.id; e.accepted = true }
        else if (e.key === Qt.Key_Escape && sel !== "") { Ui.selected = ""; e.accepted = true }
    }

    ColumnLayout {
        id: content
        width: view.availableWidth
        spacing: Theme.s(10)

        Item { implicitHeight: Theme.s(4) }

        Text {
            visible: Board.reconnecting
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s(20)
            text: S.t("Reconnecting to the engine…")
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
        }
        Repeater {
            model: view.b.notices || []
            delegate: Banner { required property string modelData; Layout.fillWidth: true; Layout.leftMargin: Theme.s(16); Layout.rightMargin: Theme.s(16); text: modelData; tone: Theme.waiting }
        }
        Banner {
            visible: (view.b.errors || []).length > 0
            Layout.fillWidth: true; Layout.leftMargin: Theme.s(16); Layout.rightMargin: Theme.s(16)
            text: (view.b.errors || []).join("\n"); tone: Theme.failed
        }
        // Replies whose chat left the board before they were sent: their text stays until copied or discarded.
        Repeater {
            model: view.b.orphans || []
            delegate: Rectangle {
                id: orphan
                required property var modelData
                Layout.fillWidth: true; Layout.leftMargin: Theme.s(16); Layout.rightMargin: Theme.s(16)
                implicitHeight: orphanCol.implicitHeight + Theme.s(20)
                radius: Theme.radiusControl
                color: Theme.card
                border.color: Theme.border
                ColumnLayout {
                    id: orphanCol
                    x: Theme.s(14); y: Theme.s(10)
                    width: parent.width - Theme.s(28)
                    spacing: Theme.s(8)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s(6)
                        PIcon { name: "warning-circle"; size: 14; color: Theme.waiting; Layout.alignment: Qt.AlignTop; Layout.topMargin: Theme.s(1) }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s(4)
                            Text {
                                Layout.fillWidth: true; wrapMode: Text.Wrap
                                text: S.t("“%@” is no longer on the board and your reply did not reach it:", [orphan.modelData.title])
                                font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.waiting
                            }
                            Text {
                                visible: !!orphan.modelData.error
                                Layout.fillWidth: true; wrapMode: Text.Wrap
                                text: orphan.modelData.error || ""
                                font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
                            }
                        }
                    }
                    TextEdit {
                        Layout.fillWidth: true
                        readOnly: true; selectByMouse: true; wrapMode: Text.Wrap
                        text: orphan.modelData.text
                        font.family: Theme.family; font.pixelSize: Theme.fs(13); color: Theme.foreground
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s(12)
                        Item { Layout.fillWidth: true }
                        QuietButton { text: S.t("Discard"); onClicked: Board.send("reply.cancel", {agentId: orphan.modelData.id}) }
                        QuietButton { text: S.t("Copy text"); onClicked: Ui.copy(orphan.modelData.text, S.t("the reply")) }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s(20); Layout.rightMargin: Theme.s(20)
            spacing: Theme.s(8)
            Text {
                Layout.fillWidth: true
                Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                    Layout.preferredWidth: Math.ceil(implicitWidth) + 1
                text: view.b.count || ""
                elide: Text.ElideRight
                font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
            }
            QuietButton {
                visible: !!view.b.collapseAll
                icon: view.b.collapseAll && view.b.collapseAll.allCollapsed ? "caret-down" : "caret-right"
                text: view.b.collapseAll ? view.b.collapseAll.label : ""
                onClicked: Board.send("board.toggleAll")
            }
            Item { Layout.fillWidth: true }
            QuietButton {
                visible: !!view.b.closeMerged
                icon: "broom"; iconSize: 14
                text: view.b.closeMerged ? view.b.closeMerged.text : ""
                tip: view.b.closeMerged ? view.b.closeMerged.tooltip : ""
                onClicked: Board.send("close.open")
            }
            QuietButton {
                text: view.b.updated || ""
                underlineOnHover: true
                tip: S.t("Refresh now (Ctrl+R)")
                onClicked: Board.send("board.refresh")
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s(16); Layout.rightMargin: Theme.s(16)
            spacing: Theme.s(10)
            Repeater {
                model: Board.pinned
                delegate: GroupSection { Layout.fillWidth: true; item: model.item; kids: model.kids }
            }
            Repeater {
                model: Board.items
                delegate: Loader {
                    id: row
                    property var m: model
                    Layout.fillWidth: true
                    sourceComponent: m.kind === "card" ? cardC : m.kind === "workspace" ? wsC : m.kind === "group" ? groupC : runC
                    Component { id: cardC; Card { item: row.m.item; profileKey: row.m.item.profileKey || "" } }
                    Component { id: wsC; WorkspaceBlock { item: row.m.item; cards: row.m.cards } }
                    Component { id: groupC; GroupSection { item: row.m.item; kids: row.m.kids } }
                    Component { id: runC; RunSection { item: row.m.item; tasks: row.m.tasks } }
                }
            }
            QuietButton {
                visible: !!view.b.showOlder
                Layout.leftMargin: Theme.s(6)
                icon: view.b.showOlder && view.b.showOlder.on ? "caret-down" : "caret-right"
                text: view.b.showOlder ? view.b.showOlder.text : ""
                onClicked: Board.send("runs.showOlder", {on: !view.b.showOlder.on})
            }
            ColumnLayout {
                visible: !!view.b.empty
                Layout.fillWidth: true
                Layout.topMargin: Theme.s(30)
                spacing: Theme.s(12)
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: view.b.empty ? view.b.empty.text : ""
                    font.family: Theme.family; font.pixelSize: Theme.fs(13); color: Theme.mutedForeground
                }
                QQC2.Button {
                    visible: view.b.empty && view.b.empty.kind === "profile"
                    Layout.alignment: Qt.AlignHCenter
                    text: S.t("Edit profiles…")
                    onClicked: Ui.editProfiles()
                }
                QQC2.Button {
                    visible: view.b.empty && view.b.empty.kind === "filed"
                    Layout.alignment: Qt.AlignHCenter
                    text: S.t("Back to All")
                    onClicked: Board.send("profiles.set", {profile: ""})
                }
            }
            // Under "No profile": what this view does not show, so everything the picker counts can be filed.
            Text {
                visible: (view.b.unshown || []).length > 0
                Layout.leftMargin: Theme.s(6); Layout.topMargin: Theme.s(8)
                text: S.t("Not shown in this view").toUpperCase()
                font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium; font.letterSpacing: 0.96
                color: Theme.mutedForeground
            }
            Repeater {
                model: view.b.unshown || []
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s(6); Layout.rightMargin: Theme.s(6)
                    spacing: Theme.s(8)
                    PIcon { name: modelData.kind === "bot" ? "robot" : "folder"; size: 14 }
                    Text {
                        Layout.fillWidth: true
                        text: modelData.name
                        elide: Text.ElideRight
                        font.family: Theme.family; font.pixelSize: Theme.fs(13); font.weight: Font.Medium; color: Theme.foreground
                    }
                    NoProfileMark { on: true; memberKey: modelData.key }
                }
            }
        }
        Item { implicitHeight: Theme.s(24) }
    }

    QQC2.BusyIndicator {
        parent: view
        anchors.centerIn: parent
        running: !view.b.loaded
        visible: running
    }
}
