import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import AgentBoard.Native

// "Close merged worktrees" (the engine's `close` section): every worktree ready to close with a checkbox (all
// checked), the ones that can't be verified (unchecked, disabled, with the reason), then progress and a summary.
// Nothing is removed before "Close" is pressed, and only the checked rows are sent.
Kirigami.Dialog {
    id: dlg
    readonly property var c: Board.close
    readonly property var ready: c.ready || []
    readonly property var blocked: c.blocked || []
    readonly property bool running: !!c.running
    readonly property bool started: running || !!c.finished
    property var selected: ({})
    readonly property int selectedCount: ready.filter(r => selected[r.id]).length

    title: c.title || ""
    preferredWidth: Kirigami.Units.gridUnit * 30
    padding: Kirigami.Units.largeSpacing
    standardButtons: QQC2.Dialog.NoButton
    showCloseButton: !running
    closePolicy: running ? QQC2.Popup.NoAutoClose : QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside
    onClosed: if (!!Board.close.open && !running) Board.send("close.dismiss")

    /// Follows the engine: opens with every ready row checked, closes when the engine closes it.
    function follow() {
        if (c.open && !dlg.opened) {
            const s = {}
            for (const r of ready) s[r.id] = true
            selected = s
            dlg.open()
        } else if (!c.open && dlg.opened) {
            dlg.close()
        }
    }
    Connections { target: Board; function onCloseChanged() { dlg.follow() } }

    component Eyebrow: Text {
        font.family: Theme.family; font.pixelSize: Theme.fs(11); font.weight: Font.DemiBold
        font.capitalization: Font.AllUppercase; font.letterSpacing: 0.6
        color: Theme.mutedForeground
    }

    component Row_: Rectangle {
        id: row
        property var r: ({})
        Layout.fillWidth: true
        implicitHeight: rowLayout.implicitHeight + Theme.s(18)
        radius: Theme.radiusControl
        color: Theme.card
        border.color: Theme.border
        opacity: r.eligible ? 1 : 0.75
        RowLayout {
            id: rowLayout
            x: Theme.s(8); y: Theme.s(9)
            width: parent.width - Theme.s(20)
            spacing: Theme.s(8)
            QQC2.CheckBox {
                Layout.alignment: Qt.AlignTop
                checked: !!row.r.eligible && !!dlg.selected[row.r.id]
                enabled: !!row.r.eligible && !dlg.started
                onToggled: { const s = Object.assign({}, dlg.selected); s[row.r.id] = checked; dlg.selected = s }
                Accessible.name: row.r.title || ""
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s(3)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s(8)
                    Text {
                        Layout.fillWidth: true
                        Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                        Layout.preferredWidth: Math.ceil(implicitWidth) + 1
                        text: row.r.title || ""
                        elide: Text.ElideMiddle
                        font.family: Theme.mono; font.pixelSize: Theme.fs(12)
                        color: row.r.eligible ? Theme.foreground : Theme.mutedForeground
                    }
                    HostBadge { host: row.r.host || "" }
                    Item { Layout.fillWidth: true }
                    Text { text: row.r.prs || ""; font.family: Theme.mono; font.pixelSize: Theme.fs(12); color: Theme.merged }
                    Item {
                        implicitWidth: Theme.s(16); implicitHeight: Theme.s(16)
                        QQC2.BusyIndicator { anchors.fill: parent; visible: !!row.r.current; running: visible }
                        PIcon {
                            anchors.centerIn: parent
                            visible: !row.r.current && !!row.r.outcome
                            name: row.r.outcome === "closed" ? "check-circle" : row.r.outcome === "skipped" ? "warning-circle" : "x-circle"
                            size: 16
                            color: row.r.outcome === "closed" ? Theme.passing : row.r.outcome === "skipped" ? Theme.waiting : Theme.failed
                        }
                    }
                }
                Text {
                    visible: !!row.r.blocker
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: row.r.blocker || ""
                    font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
                }
                Text {
                    visible: !!row.r.outcomeText
                    Layout.fillWidth: true; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                    text: row.r.outcomeText || ""
                    font.family: Theme.family; font.pixelSize: Theme.fs(12)
                    color: row.r.outcome === "skipped" ? Theme.waiting : Theme.failed
                }
            }
        }
    }

    ColumnLayout {
        spacing: Theme.s(14)
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: dlg.c.intro || ""
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
        }
        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(rows.implicitHeight, Theme.s(440))
            QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff
            contentWidth: availableWidth
            ColumnLayout {
                id: rows
                width: parent.width
                spacing: Theme.s(14)
                ColumnLayout {
                    visible: dlg.ready.length > 0
                    Layout.fillWidth: true
                    spacing: Theme.s(6)
                    Eyebrow { text: dlg.c.readyLabel || "" }
                    Repeater { model: dlg.ready; delegate: Row_ { required property var modelData; r: modelData } }
                }
                ColumnLayout {
                    visible: dlg.blocked.length > 0
                    Layout.fillWidth: true
                    spacing: Theme.s(6)
                    Eyebrow { text: dlg.c.blockedLabel || "" }
                    Repeater { model: dlg.blocked; delegate: Row_ { required property var modelData; r: modelData } }
                }
            }
        }
        Kirigami.Separator { Layout.fillWidth: true }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s(10)
            QQC2.BusyIndicator { visible: dlg.running; running: visible; implicitWidth: Theme.s(20); implicitHeight: Theme.s(20) }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: dlg.c.finished ? (dlg.c.summary || "") : dlg.running ? (dlg.c.progress || "")
                      : S.t("%d of %d selected", [dlg.selectedCount, dlg.ready.length])
                font.family: Theme.family; font.pixelSize: Theme.fs(dlg.c.finished ? 13 : 12); font.weight: dlg.c.finished ? Font.Medium : Font.Normal
                color: dlg.c.finished ? Theme.foreground : Theme.mutedForeground
            }
            QQC2.Button {
                visible: !dlg.started
                text: S.t("Cancel")
                icon.name: "dialog-cancel"
                onClicked: Board.send("close.dismiss")
            }
            QQC2.Button {
                visible: !dlg.started
                highlighted: true
                enabled: dlg.selectedCount > 0
                text: dlg.selectedCount === 1 ? S.t("Close %d worktree", [1]) : S.t("Close %d worktrees", [dlg.selectedCount])
                icon.name: "edit-delete"
                // Only the checked, ready rows of this confirmation, in the order shown.
                onClicked: Board.send("close.confirm", {ids: dlg.ready.filter(r => dlg.selected[r.id]).map(r => r.id)})
            }
            QQC2.Button {
                visible: !!dlg.c.finished
                highlighted: true
                text: S.t("Done")
                icon.name: "dialog-ok"
                onClicked: Board.send("close.dismiss")
            }
        }
    }
}
