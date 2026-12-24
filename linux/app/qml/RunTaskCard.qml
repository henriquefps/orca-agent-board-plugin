import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// One task of a Run and its worker: the title, its note, where it runs, its state, agent and model, its PR.
Rectangle {
    id: t
    required property var item
    readonly property string stop: item.agentId ? "card:" + item.agentId : ""
    readonly property bool selected: stop.length > 0 && Ui.selected === stop
    readonly property color tint: item.state === "queued" || item.state === "blocked" ? Theme.mutedForeground : Theme.tint(item.status)
    readonly property string icon: item.state === "gate" ? "signpost" : item.state === "question" ? "question"
        : item.state === "queued" || item.state === "blocked" ? "circle-dashed" : item.state === "review" ? "check-circle"
        : Theme.statusIcon(item.status)
    function activate() { if (item.workspaceId) { if (stop) Ui.selected = stop; Ui.openAgent(item.workspaceId, item.agentId || "") } }
    Component.onCompleted: Ui.register(stop, t)
    Component.onDestruction: Ui.unregister(stop, t)

    implicitHeight: col.implicitHeight + Theme.s(28)
    radius: Theme.radiusCard
    color: area.containsMouse || selected ? Theme.cardHover : Theme.card
    border.width: selected ? 1.5 : 1
    border.color: selected ? Qt.alpha(Theme.primary, 0.55) : Theme.border
    opacity: item.stale ? 0.7 : 1

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: t.item.workspaceId ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: (e) => { if (e.button === Qt.RightButton) menu.popup(); else t.activate() }
        QQC2.ToolTip.visible: containsMouse
        QQC2.ToolTip.text: t.item.stale || (t.item.workspaceId ? S.t("Open the worker's chat in Orca") : S.t("Task %@", [t.item.taskId]))
        QQC2.ToolTip.delay: 800
    }
    ColumnLayout {
        id: col
        x: Theme.s(16); y: Theme.s(14)
        width: parent.width - Theme.s(32)
        spacing: Theme.s(6)
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s(10)
            Item {
                Layout.alignment: Qt.AlignTop
                implicitWidth: Theme.s(20); implicitHeight: Theme.s(20)
                PIcon { anchors.centerIn: parent; name: t.icon; size: 16; color: t.tint; spinning: t.item.state === "running" }
            }
            Text {
                Layout.fillWidth: true
                text: t.item.title || ""
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                font.family: Theme.family; font.pixelSize: Theme.fs(14)
                font.weight: t.item.strong ? Font.DemiBold : Font.Medium
                color: t.item.muted ? Theme.mutedForeground : Theme.foreground
            }
            Text {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: Theme.s(2)
                text: t.item.time || ""
                font.family: Theme.mono; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
            }
            NoProfileMark { Layout.alignment: Qt.AlignTop; on: !!t.item.noProfile; memberKey: t.item.profileKey || "" }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s(30)
            spacing: Theme.s(4)
            Text {
                visible: !!t.item.note
                Layout.fillWidth: true
                text: t.item.note || ""
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                lineHeight: 1.18
                font.family: Theme.family; font.pixelSize: Theme.fs(13); color: Theme.mutedForeground
            }
            RowLayout {
                visible: !!t.item.where
                Layout.fillWidth: true
                spacing: Theme.s(8)
                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                    Layout.preferredWidth: Math.ceil(implicitWidth) + 1
                    text: t.item.where || ""
                    elide: Text.ElideMiddle
                    font.family: t.item.workspaceId ? Theme.mono : Theme.family
                    font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
                }
                HostBadge { visible: !!t.item.host; host: t.item.host || ""; stale: !!t.item.stale }
                PrBadges { visible: list.length > 0; list: t.item.prs || [] }
                Item { Layout.fillWidth: true }
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s(10)
                Text { text: t.item.label || ""; font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium; color: t.tint }
                Text { visible: !!t.item.model; text: t.item.model || ""; font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground }
                Row {
                    visible: t.item.state === "review"
                    spacing: Theme.s(4)
                    PIcon { name: "eye"; size: 14; color: Theme.unread; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: S.t("Review"); font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium; color: Theme.unread }
                }
            }
        }
    }
    QQC2.Menu {
        id: menu
        QQC2.MenuItem { visible: !!t.item.sessionRef; height: visible ? implicitHeight : 0; text: S.t("Copy Orca session id"); onTriggered: Ui.copy(t.item.sessionRef, t.item.sessionRef) }
        QQC2.MenuItem { text: S.t("Copy task id"); onTriggered: Ui.copy(t.item.taskId, t.item.taskId) }
        QQC2.MenuItem { visible: !!t.item.dispatchId; height: visible ? implicitHeight : 0; text: S.t("Copy dispatch id"); onTriggered: Ui.copy(t.item.dispatchId, t.item.dispatchId) }
    }
}
