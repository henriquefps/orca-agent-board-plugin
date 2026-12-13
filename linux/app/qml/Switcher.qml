import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.layershell as LayerShell
import AgentBoard.Native

// The quick switcher: a small window centred on the active screen (a layer-shell surface on Plasma Wayland, as
// KRunner is) that finds and jumps: agents, projects, workspaces and the Recent list. Enter opens; Ctrl+Enter also
// brings Orca to the front; Ctrl+R replies from the board (the chat's card, its reply field open); Ctrl+C copies the
// Orca session id; Esc (or clicking elsewhere) closes.
Window {
    id: sw
    width: 640
    height: 452
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    title: S.t("Quick switcher")

    LayerShell.Window.scope: "agent-board-switcher"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorNone
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.activateOnShow: true
    LayerShell.Window.wantsToBeOnActiveScreen: true

    property var entries: []
    property int current: 0
    property string emptyText: ""
    property string message: ""
    property bool danger: false
    property bool busy: false
    property string selectKey: ""
    property bool shownOnce: false

    property bool chooseWhenListed: false
    /// Ctrl+R took the chat to the board: select this card there.
    signal replied(string stop)
    /// Opens on the row `key`; `choose`: then opens it, as Enter does.
    function openOn(key, choose) {
        selectKey = key
        chooseWhenListed = !!choose
        message = ""
        busy = false
        field.text = ""
        query("")
        show()
        raise()
        requestActivate()
        field.forceActiveFocus()
        shownOnce = false
        armClose.restart()
        Board.send("board.refresh")
    }
    function hideNow() { sw.hide(); message = "" }

    function query(text) {
        Ui.request("switcher.query", {text: text}, (ok, r) => {
            if (!ok || field.text !== text) return
            const keep = selectKey || (entries[current] ? entries[current].key : "")
            entries = r.entries || []
            emptyText = r.empty || ""
            let i = keep ? entries.findIndex(e => e.key === keep) : -1
            current = i >= 0 && (selectKey || text === lastQuery) ? i : 0
            const chosen = chooseWhenListed && selectKey && i >= 0
            selectKey = ""
            chooseWhenListed = false
            lastQuery = text
            if (chosen) Qt.callLater(() => sw.choose(false))
            list.positionViewAtIndex(current, ListView.Contain)
        })
    }
    property string lastQuery: ""

    function move(d) {
        if (entries.length === 0) return
        current = Math.max(0, Math.min(entries.length - 1, current + d))
        list.positionViewAtIndex(current, ListView.Contain)
    }
    function choose(front, index) {
        const e = entries[index === undefined ? current : index]
        if (!e || busy) return
        current = entries.indexOf(e)
        busy = true
        danger = false
        message = S.t("Opening in Orca…")
        const p = {key: e.key}
        if (front) p.bringToFront = true
        Ui.request("switcher.choose", p, (ok, r, err) => {
            busy = false
            if (ok && r.opened) {
                if (r.activate) Desktop.raiseOrca()
                hideNow()
            } else {
                danger = true
                message = ok ? S.t("Orca could not open this agent.") : (err.message || S.t("Orca could not open this agent."))
            }
        })
    }
    /// Ctrl+R: the board shows the chat's card with its reply field open (with the suggestion, like the card's line).
    function replyCurrent() {
        const e = entries[current]
        if (!e || busy) return
        Ui.request("switcher.reply", {key: e.key}, (ok, r, err) => {
            if (!ok || r.message) { danger = true; message = ok ? r.message : (err.message || ""); return }
            hideNow()
            sw.replied(r.stop)
        })
    }
    function copyCurrent() {
        const e = entries[current]
        if (!e) return
        if (e.sessionRef) { Desktop.copy(e.sessionRef); danger = false; message = S.t("Copied %@", [e.sessionRef]) }
        else { danger = true; message = S.t("This agent has no Orca session id yet") }
    }

    // Clicking elsewhere closes it (after it had the keyboard once).
    Timer { id: armClose; interval: 400; onTriggered: sw.shownOnce = true }
    onActiveChanged: if (!active && visible && shownOnce) hideNow()

    Connections {
        target: Board
        function onBoardChanged() { if (sw.visible) requery.restart() }
    }
    Timer { id: requery; interval: 300; onTriggered: sw.query(field.text) }

    Shortcut { sequences: [StandardKey.ZoomIn, "Ctrl+="]; onActivated: Board.send("settings.zoom", {action: "in"}) }
    Shortcut { sequences: [StandardKey.ZoomOut, "Ctrl+-"]; onActivated: Board.send("settings.zoom", {action: "out"}) }
    Shortcut { sequence: "Ctrl+0"; onActivated: Board.send("settings.zoom", {action: "actual"}) }

    Rectangle {
        anchors.fill: parent
        radius: 14
        color: Theme.card
        border.color: Theme.input
        border.width: 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 1
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.s(58)
                Layout.leftMargin: Theme.s(18); Layout.rightMargin: Theme.s(18)
                spacing: Theme.s(12)
                PIcon { name: "magnifying-glass"; size: 20 }
                TextInput {
                    id: field
                    Layout.fillWidth: true
                    font.family: Theme.family; font.pixelSize: Theme.fs(18)
                    color: Theme.foreground
                    selectionColor: Theme.unread
                    selectedTextColor: "white"
                    clip: true
                    focus: true
                    onTextEdited: { sw.message = ""; sw.query(text) }
                    Text {
                        anchors.fill: parent
                        visible: field.text.length === 0
                        text: S.t("Jump to an agent, project or workspace")
                        font: field.font
                        color: Theme.mutedForeground
                        elide: Text.ElideRight
                    }
                    Keys.onPressed: (e) => {
                        const ctrl = e.modifiers & Qt.ControlModifier
                        if (e.key === Qt.Key_Escape) { sw.hideNow(); e.accepted = true }
                        else if (e.key === Qt.Key_Down || (ctrl && e.key === Qt.Key_N)) { sw.move(1); e.accepted = true }
                        else if (e.key === Qt.Key_Up || (ctrl && e.key === Qt.Key_P)) { sw.move(-1); e.accepted = true }
                        else if (e.key === Qt.Key_PageDown) { sw.move(7); e.accepted = true }
                        else if (e.key === Qt.Key_PageUp) { sw.move(-7); e.accepted = true }
                        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sw.choose(!!ctrl); e.accepted = true }
                        else if (ctrl && e.key === Qt.Key_C && field.selectedText.length === 0) { sw.copyCurrent(); e.accepted = true }
                        else if (ctrl && e.key === Qt.Key_R) { sw.replyCurrent(); e.accepted = true }
                    }
                }
                HostBadge {
                    readonly property var picked: (Board.machines.hosts || []).find(h => h.picked)
                    visible: !!picked
                    host: picked ? picked.label : ""
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Text {
                    anchors.centerIn: parent
                    visible: sw.entries.length === 0
                    text: sw.emptyText
                    font.family: Theme.family; font.pixelSize: Theme.fs(13); color: Theme.mutedForeground
                }
                ListView {
                    id: list
                    anchors.fill: parent
                    anchors.margins: Theme.s(8)
                    clip: true
                    model: sw.entries
                    spacing: Theme.s(2)
                    boundsBehavior: Flickable.StopAtBounds
                    readonly property bool labelled: sw.entries.some(e => e.section === "recent")
                    QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
                    delegate: Column {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === sw.current
                        readonly property bool agent: modelData.kind === "agent"
                        width: list.width - Theme.s(10)
                        Text {
                            visible: list.labelled && (row.index === 0 || sw.entries[row.index - 1].section !== row.modelData.section)
                            leftPadding: Theme.s(12)
                            topPadding: Theme.s(row.index === 0 ? 4 : 10)
                            bottomPadding: Theme.s(2)
                            text: row.modelData.sectionLabel
                            font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
                            color: Theme.mutedForeground
                        }
                        Rectangle {
                            width: parent.width
                            height: inner.implicitHeight + Theme.s(18)
                            radius: Theme.radiusControl
                            color: row.selected ? Theme.muted : hover.containsMouse ? Theme.cardHover : "transparent"
                            RowLayout {
                                id: inner
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s(12); anchors.rightMargin: Theme.s(12)
                                spacing: Theme.s(12)
                                Item {
                                    implicitWidth: Theme.s(20); implicitHeight: Theme.s(20)
                                    Layout.alignment: Qt.AlignTop
                                    StatusIcon { visible: row.agent; status: row.modelData.status || "done" }
                                    PIcon {
                                        visible: !row.agent
                                        anchors.centerIn: parent
                                        name: row.modelData.kind === "project" ? "folder" : "git-branch"
                                        size: 16
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s(3)
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.modelData.title
                                        elide: Text.ElideRight
                                        font.family: Theme.family; font.pixelSize: Theme.fs(14)
                                        font.weight: row.modelData.strong ? Font.DemiBold : Font.Medium
                                        color: row.agent && row.modelData.status === "done" ? Theme.mutedForeground : Theme.foreground
                                    }
                                    Text {
                                        visible: !!row.modelData.suggestion
                                        Layout.fillWidth: true
                                        text: "↳ " + (row.modelData.suggestion || "").replace(/\n/g, " ")
                                        elide: Text.ElideRight
                                        font.family: Theme.family; font.pixelSize: Theme.fs(13); font.italic: true
                                        color: Theme.mutedForeground
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s(8)
                                        Avatar { visible: !!row.modelData.avatar; avatar: row.modelData.avatar || ({}); size: 16 }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                    Layout.preferredWidth: Math.ceil(implicitWidth) + 1
                                            text: row.modelData.detail
                                            elide: Text.ElideMiddle
                                            font.family: Theme.mono; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
                                        }
                                        HostBadge { host: row.modelData.host; fill: row.selected ? Theme.accent : Theme.muted }
                                        Item { Layout.fillWidth: true }
                                    }
                                }
                                Text {
                                    Layout.alignment: Qt.AlignTop
                                    text: row.modelData.time
                                    font.family: row.agent ? Theme.mono : Theme.family
                                    font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
                                }
                            }
                            MouseArea {
                                id: hover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: sw.choose(false, row.index)
                            }
                        }
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.s(36)
                Layout.leftMargin: Theme.s(16); Layout.rightMargin: Theme.s(16)
                spacing: Theme.s(14)
                Text {
                    visible: sw.message.length > 0
                    Layout.fillWidth: true
                    text: sw.message
                    elide: Text.ElideMiddle
                    font.family: Theme.family; font.pixelSize: Theme.fs(12)
                    color: sw.danger ? Theme.failed : Theme.mutedForeground
                }
                // The hints that fit: the rarer ones give way first.
                Item {
                    id: hints
                    visible: sw.message.length === 0
                    Layout.fillWidth: true
                    implicitHeight: Theme.s(20)
                    readonly property var all: [["↑↓", S.t("move")], ["Enter", S.t("open")], ["Ctrl+Enter", S.t("open and show Orca")],
                                                ["Ctrl+R", S.t("reply")], ["Ctrl+C", S.t("copy id")], ["Esc", S.t("close")]]
                    readonly property var sets: [all, [all[0], all[1], all[3], all[4], all[5]], [all[0], all[1], all[3], all[5]], [all[1], all[5]]]
                    readonly property int fit: {
                        if (measure.count < sets.length || width <= 0) return 0
                        for (let i = 0; i < sets.length; i++) if (measure.itemAt(i) && measure.itemAt(i).implicitWidth <= width) return i
                        return sets.length - 1
                    }
                    component HintRow: Row {
                        property var keys: []
                        spacing: Theme.s(14)
                        Repeater {
                            model: parent.keys
                            delegate: Row {
                                required property var modelData
                                spacing: Theme.s(5)
                                Text { text: modelData[0]; font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium; color: Theme.foreground }
                                Text { text: modelData[1]; font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground }
                            }
                        }
                    }
                    Repeater { id: measure; model: hints.sets; delegate: HintRow { required property var modelData; keys: modelData; visible: false } }
                    HintRow { anchors.verticalCenter: parent.verticalCenter; keys: hints.sets[hints.fit] }
                }
                Text {
                    text: sw.entries.length === 1 ? S.t("%d result", [1]) : S.t("%d results", [sw.entries.length])
                    font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
                }
            }
        }
        ZoomBadge {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s(48)
            percent: Board.header.zoom || 100
        }
    }
}
