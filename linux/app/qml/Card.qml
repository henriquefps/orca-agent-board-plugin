import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// One agent: status icon, title, time and ⋯; its last message; Orca's suggested reply; where it is (project /
// workspace, machine, PRs); how it is (state, agent, children, Sent/Queued, Reply or Answer in Orca); its parent and fork
// lines; the reply field when open. A click opens it on its chat tab.
Rectangle {
    id: card
    required property var item
    property string profileKey
    readonly property string stop: "card:" + (item.id || "")
    readonly property bool selected: Ui.selected === stop
    readonly property bool renaming: Ui.renaming === item.id && !!item.id
    readonly property bool stale: !!item.stale
    readonly property int indent: Theme.s(30)
    function activate() { Ui.selected = stop; Ui.openAgent(item.workspaceId, item.id) }
    function reply(prefill) { Ui.selected = stop; Board.send("reply.open", {agentId: item.id, prefill: !!prefill}) }

    Component.onCompleted: Ui.register(stop, card)
    Component.onDestruction: Ui.unregister(stop, card)
    onStopChanged: Ui.register(stop, card)

    implicitHeight: col.implicitHeight + Theme.s(28)
    radius: Theme.radiusCard
    color: area.containsMouse || selected ? Theme.cardHover : Theme.card
    border.width: selected ? 1.5 : 1
    border.color: selected ? Qt.alpha(Theme.primary, 0.55) : Theme.border
    opacity: stale ? 0.7 : 1
    Behavior on color { ColorAnimation { duration: 120 } }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (e) => {
            if (e.button === Qt.RightButton) { Ui.selected = card.stop; menu.popup() }
            else card.activate()
        }
        QQC2.ToolTip.visible: containsMouse && card.stale
        QQC2.ToolTip.text: card.item.stale || ""
        QQC2.ToolTip.delay: 800
    }
    // Clicks on the reply field's empty parts never open the agent (it sits under the field, over the card's area).
    MouseArea {
        visible: !!card.item.draft
        x: replyLoader.x + col.x; y: replyLoader.y + col.y
        width: replyLoader.width; height: replyLoader.height
        acceptedButtons: Qt.LeftButton | Qt.RightButton
    }

    ColumnLayout {
        id: col
        x: Theme.s(16)
        y: Theme.s(14)
        width: parent.width - Theme.s(32)
        spacing: Theme.s(6)

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s(10)
            StatusIcon { Layout.alignment: Qt.AlignTop; status: card.item.status || "done" }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s(6)
                PIcon { visible: !!card.item.homeChat; name: "house"; size: 14; Layout.alignment: Qt.AlignTop; Layout.topMargin: Theme.s(3) }
                PIcon { visible: !!card.item.forked; name: "git-fork"; size: 14; Layout.alignment: Qt.AlignTop; Layout.topMargin: Theme.s(3) }
                Text {
                    visible: !card.renaming
                    Layout.fillWidth: true
                    text: card.item.title || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font.family: Theme.family
                    font.pixelSize: Theme.fs(14)
                    font.weight: card.item.strong || card.item.status === "working" ? Font.DemiBold : Font.Medium
                    color: card.item.status === "done" ? Theme.mutedForeground : Theme.foreground
                }
                Rectangle {
                    visible: card.renaming
                    Layout.fillWidth: true
                    implicitHeight: renameField.implicitHeight + Theme.s(4)
                    radius: Theme.radiusSmall
                    color: Theme.background
                    border.color: Qt.alpha(Theme.primary, 0.6)
                    border.width: 1
                    TextInput {
                        id: renameField
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s(6); anchors.rightMargin: Theme.s(6)
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Theme.family; font.pixelSize: Theme.fs(14); font.weight: Font.DemiBold
                        color: Theme.foreground
                        selectionColor: Theme.unread
                        clip: true
                        onVisibleChanged: if (visible) { text = card.item.title || ""; forceActiveFocus(); selectAll() }
                        Keys.onReturnPressed: { Board.send("agent.rename", {agentId: card.item.id, title: text}); Ui.renaming = "" }
                        Keys.onEnterPressed: { Board.send("agent.rename", {agentId: card.item.id, title: text}); Ui.renaming = "" }
                        Keys.onEscapePressed: Ui.renaming = ""
                        onActiveFocusChanged: if (!activeFocus && card.renaming) Ui.renaming = ""
                    }
                    QQC2.ToolTip.visible: card.renaming
                    QQC2.ToolTip.text: S.t("Enter saves, Esc cancels")
                }
            }
            Text {
                visible: !!card.item.time
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: Theme.s(2)
                text: card.item.time || ""
                font.family: Theme.mono; font.pixelSize: Theme.fs(12)
                color: Theme.mutedForeground
            }
            NoProfileMark { Layout.alignment: Qt.AlignTop; on: !!card.item.noProfile; memberKey: card.item.profileKey || "" }
            Item {
                Layout.alignment: Qt.AlignTop
                implicitWidth: Theme.s(28); implicitHeight: Theme.s(22)
                Rectangle { anchors.fill: parent; radius: 6; color: dots.containsMouse || menu.visible ? Theme.muted : "transparent" }
                PIcon { anchors.centerIn: parent; name: "dots-three"; size: 18; color: dots.containsMouse ? Theme.foreground : Theme.mutedForeground }
                Tip {
                    id: dots
                    anchors.fill: parent
                    text: S.t("Actions")
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: menu.popup(parent, 0, parent.height)
                }
            }
        }

        Text {
            visible: !!card.item.message
            Layout.fillWidth: true
            Layout.leftMargin: card.indent
            text: card.item.message || ""
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            lineHeight: 1.18
            font.family: Theme.family; font.pixelSize: Theme.fs(13)
            color: Theme.mutedForeground
        }

        // Orca's suggested reply: a click opens the reply field with it, selected so typing replaces it.
        Item {
            id: suggestionRow
            visible: !!card.item.suggestion
            Layout.fillWidth: true
            Layout.leftMargin: card.indent
            implicitHeight: suggestionLine.implicitHeight
          Row {
            id: suggestionLine
            width: parent.width
            spacing: Theme.s(6)
            Text { id: arrow; text: "↳"; font.family: Theme.family; font.pixelSize: Theme.fs(13); color: suggestionText.color }
            Text {
                id: suggestionText
                width: suggestionRow.width - arrow.width - Theme.s(6)
                text: (card.item.suggestion || "").replace(/\n/g, " ")
                elide: Text.ElideRight
                font.family: Theme.family; font.pixelSize: Theme.fs(13); font.italic: true
                color: suggestionArea.containsMouse ? Theme.foreground : Theme.mutedForeground
            }
          }
            Accessible.name: S.t("Suggested reply: %@", [card.item.suggestion || ""])
            Tip {
                id: suggestionArea
                anchors.fill: parent
                text: S.t("Orca's suggested reply: %@. Click to reply with it; you can edit it before sending.", [card.item.suggestion || ""])
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: card.reply(true)
            }
        }

        // Where: project / workspace (List only), the machine, the pull requests.
        RowLayout {
            visible: !!card.item.projectLine || !!card.item.host || (card.item.prs || []).length > 0
            Layout.fillWidth: true
            Layout.leftMargin: card.indent
            spacing: Theme.s(8)
            Avatar { visible: !!card.item.avatar; avatar: card.item.avatar || ({}); size: 16 }
            Text {
                visible: !!card.item.projectLine
                Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                    Layout.preferredWidth: Math.ceil(implicitWidth) + 1
                Layout.fillWidth: true
                text: card.item.projectLine || ""
                elide: Text.ElideMiddle
                font.family: Theme.mono; font.pixelSize: Theme.fs(12)
                color: Theme.mutedForeground
            }
            HostBadge { visible: !!card.item.host; host: card.item.host || ""; stale: card.stale }
            PrBadges { visible: list.length > 0; list: card.item.prs || [] }
            Item { Layout.fillWidth: true }
        }

        // How: the state, the agent, its children, Sent/Queued, Reply or Answer in Orca.
        Flow {
            readonly property var kids: card.item.children
            visible: !!card.item.showStatus || !!card.item.tail || !!kids || !!card.item.answerInOrca || !!card.item.replyButton || !!card.item.mark
            Layout.fillWidth: true
            Layout.leftMargin: card.indent
            spacing: Theme.s(10)
            Text {
                visible: !!card.item.showStatus
                text: card.item.statusLabel || ""
                font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
                color: Theme.tint(card.item.status)
            }
            Text {
                visible: !!card.item.tail
                text: card.item.tail || ""
                font.family: Theme.family; font.pixelSize: Theme.fs(12)
                color: Theme.mutedForeground
            }
            Row {
                id: kidsRow
                visible: !!parent.kids
                spacing: Theme.s(5)
                readonly property var k: parent.kids || ({count: 0})
                PIcon { name: "git-branch"; size: 14; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: kidsRow.k.count > 1 ? S.t("%d children", [kidsRow.k.count]) : S.t("%d child", [kidsRow.k.count])
                    font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
                }
                Repeater {
                    model: [
                        ["waiting", kidsRow.k.waiting, kidsRow.k.waiting > 1 ? "%d need you" : "%d needs you"],
                        ["failed", kidsRow.k.failed, "%d failed"], ["working", kidsRow.k.working, "%d running"],
                        ["unread", kidsRow.k.unread, "%d unread"]
                    ].filter(p => p[1] > 0)
                    delegate: Text {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        text: "· " + S.t(modelData[2], [modelData[1]])
                        font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
                        color: Theme.tint(modelData[0])
                    }
                }
            }
            // "Sent 14:32" / "Queued 14:32" after a reply.
            Item {
                id: markItem
                visible: !!card.item.mark
                readonly property var m: card.item.mark || ({})
                implicitWidth: markRow.implicitWidth; implicitHeight: markRow.implicitHeight
                Row {
                    id: markRow
                    spacing: Theme.s(4)
                    PIcon { name: markItem.m.queued ? "clock" : "check"; size: 14; color: markText.color; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        id: markText
                        anchors.verticalCenter: parent.verticalCenter
                        text: markItem.m.text || ""
                        font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
                        color: markItem.m.queued ? Theme.mutedForeground : Theme.passing
                    }
                }
                Tip { anchors.fill: parent; text: markItem.m.tooltip || "" }
            }
            // A finished, unread chat: a quiet Reply.
            Rectangle {
                visible: !!card.item.replyButton
                radius: 5
                color: replyTip.containsMouse ? Theme.muted : "transparent"
                border.color: Theme.input
                border.width: 1
                implicitWidth: replyRow.implicitWidth + Theme.s(12)
                implicitHeight: replyRow.implicitHeight + Theme.s(2)
                Row {
                    id: replyRow
                    anchors.centerIn: parent
                    spacing: Theme.s(4)
                    PIcon { name: "arrow-bend-up-left"; size: 12; color: Theme.foreground; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        text: S.t("Reply")
                        font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
                        color: Theme.foreground
                    }
                }
                Tip {
                    id: replyTip
                    anchors.fill: parent
                    text: S.t("Reply to this chat (Space)")
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.reply(false)
                }
            }
            // The chat waits on a prompt: answer it in Orca.
            Rectangle {
                visible: !!card.item.answerInOrca
                radius: 5
                color: answer.containsMouse ? Theme.muted : "transparent"
                border.color: Theme.input
                border.width: 1
                implicitWidth: answerRow.implicitWidth + Theme.s(12)
                implicitHeight: answerRow.implicitHeight + Theme.s(2)
                Row {
                    id: answerRow
                    anchors.centerIn: parent
                    spacing: Theme.s(4)
                    PIcon { name: "arrow-up-right"; size: 12; color: Theme.foreground; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        text: S.t("Answer in Orca")
                        font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
                        color: Theme.foreground
                    }
                }
                Tip {
                    id: answer
                    anchors.fill: parent
                    text: S.t("The chat waits on a prompt (a question or a permission): answer it in Orca. A typed reply would only queue.")
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.activate()
                }
            }
        }

        // "child of …" (List only) and "forked from …".
        RowLayout {
            visible: !!card.item.parent
            Layout.fillWidth: true
            Layout.leftMargin: card.indent
            spacing: Theme.s(5)
            readonly property var p: card.item.parent || ({})
            PIcon { name: "git-branch"; size: 14 }
            Text { text: parent.p.before || ""; font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground }
            Avatar { visible: !!parent.p.avatar; avatar: parent.p.avatar || ({}); size: 16 }
            Text {
                Layout.fillWidth: true
                text: (parent.p.label || "") + (parent.p.after || "")
                elide: Text.ElideRight
                font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
            }
        }
        RowLayout {
            visible: !!card.item.fork
            Layout.fillWidth: true
            Layout.leftMargin: card.indent
            spacing: Theme.s(5)
            PIcon { name: "git-fork"; size: 14 }
            Text {
                Layout.fillWidth: true
                text: card.item.fork || ""
                elide: Text.ElideRight
                font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
            }
        }
        Loader {
            id: replyLoader
            active: !!card.item.draft
            visible: active
            Layout.fillWidth: true
            Layout.leftMargin: card.indent
            Layout.topMargin: Theme.s(4)
            sourceComponent: ReplyBox { agentId: card.item.id || ""; draft: card.item.draft || ({}) }
        }
    }

    CardMenu { id: menu; card: card.item; profileKey: card.profileKey; onReply: card.reply(false) }
}
