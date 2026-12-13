import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// The inline reply field inside a card (the engine's `draft`): the queue note, the text with Orca's suggestion as
// ghost text, the outdated note, the error, the hint, Cancel and Send. Enter sends, Shift+Enter adds a line, Tab takes
// the ghost suggestion, Esc cancels. Nothing is sent without Enter or Send.
ColumnLayout {
    id: box
    property string agentId
    property var draft: ({})
    spacing: Theme.s(8)

    property int appliedRev: -1
    property int appliedFocus: -1
    property bool applying: false

    function flush() {
        if (pushText.running) { pushText.stop(); Board.send("reply.setText", {agentId: agentId, text: area.text}) }
    }
    function send() { flush(); Board.send("reply.send", {agentId: agentId}) }
    function cancel() { pushText.stop(); Board.send("reply.cancel", {agentId: agentId}) }

    // The engine's text wins when it replaced it (a prefill, Tab, the text back after a refusal) or on first show;
    // otherwise the field keeps what the person types.
    function sync() {
        if (!draft) return
        if (draft.rev !== appliedRev) {
            appliedRev = draft.rev
            if (area.text !== draft.text) { applying = true; area.text = draft.text; area.cursorPosition = area.length; applying = false }
        }
        if (draft.focus !== undefined && draft.focus !== appliedFocus) {
            appliedFocus = draft.focus
            Qt.callLater(() => {
                area.forceActiveFocus()
                if (box.draft.selectAll) area.selectAll(); else area.cursorPosition = area.length
            })
        }
    }
    onDraftChanged: sync()
    Component.onCompleted: { applying = true; area.text = draft.text || ""; applying = false; appliedRev = draft.rev || 0; sync() }

    Timer { id: pushText; interval: 150; onTriggered: Board.send("reply.setText", {agentId: box.agentId, text: area.text}) }

    RowLayout {
        visible: !!box.draft.queueNote
        Layout.fillWidth: true
        spacing: Theme.s(6)
        PIcon { name: "clock"; size: 14; Layout.alignment: Qt.AlignTop; Layout.topMargin: Theme.s(1) }
        Text {
            Layout.fillWidth: true
            text: box.draft.queueNote || ""
            wrapMode: Text.Wrap
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: Math.min(area.implicitHeight, area.lineHeight * 6) + Theme.s(18)
        radius: Theme.radiusControl
        color: Theme.background
        border.width: 1
        border.color: area.activeFocus ? Qt.alpha(Theme.primary, 0.6) : Theme.input
        opacity: box.draft.editable === false ? 0.7 : 1

        // Orca's suggested reply as ghost text, like its composer; the placeholder when there is none.
        Row {
            visible: area.length === 0 && !area.preeditText
            x: Theme.s(12); y: Theme.s(9)
            width: parent.width - Theme.s(24)
            spacing: Theme.s(8)
            Text {
                width: Math.min(implicitWidth, parent.width - (keycap.visible ? keycap.width + parent.spacing : 0))
                text: box.draft.ghost || box.draft.placeholder || ""
                font.family: Theme.family; font.pixelSize: Theme.fs(13); font.italic: !!box.draft.ghost
                color: Qt.alpha(Theme.mutedForeground, 0.85)
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }
            Rectangle {
                id: keycap
                visible: !!box.draft.ghost
                width: tabText.implicitWidth + Theme.s(10); height: tabText.implicitHeight
                radius: 4
                color: "transparent"
                border.color: Theme.border
                Text { id: tabText; anchors.centerIn: parent; text: "tab"; font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium; color: Theme.mutedForeground }
            }
        }

        QQC2.ScrollView {
            id: scroll
            anchors.fill: parent
            anchors.leftMargin: Theme.s(12); anchors.rightMargin: Theme.s(6)
            anchors.topMargin: Theme.s(9); anchors.bottomMargin: Theme.s(9)
            QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff
            TextEdit {
                id: area
                objectName: "replyArea"
                readonly property bool isReplyField: true
                readonly property real lineHeight: Math.ceil(font.pixelSize * 1.35)
                width: scroll.availableWidth
                wrapMode: TextEdit.Wrap
                readOnly: box.draft.editable === false
                selectByMouse: true
                persistentSelection: false
                font.family: Theme.family; font.pixelSize: Theme.fs(13)
                color: Theme.foreground
                selectionColor: Theme.unread
                selectedTextColor: "white"
                Accessible.name: S.t("Reply")
                onTextChanged: if (!box.applying) pushText.restart()
                Keys.onPressed: (e) => {
                    const mods = e.modifiers & (Qt.ShiftModifier | Qt.AltModifier | Qt.ControlModifier | Qt.MetaModifier)
                    if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(mods & (Qt.ShiftModifier | Qt.AltModifier))) {
                        if (area.preeditText.length > 0) return
                        box.send(); e.accepted = true
                    } else if (e.key === Qt.Key_Escape) {
                        box.cancel(); e.accepted = true
                    } else if (e.key === Qt.Key_Tab && mods === 0 && !!box.draft.ghost && area.length === 0) {
                        Board.send("reply.acceptGhost", {agentId: box.agentId}); e.accepted = true
                    }
                }
            }
        }
    }

    RowLayout {
        visible: !!box.draft.outdated
        Layout.fillWidth: true
        spacing: Theme.s(6)
        PIcon { name: "clock"; size: 14; color: Theme.waiting; Layout.alignment: Qt.AlignTop; Layout.topMargin: Theme.s(1) }
        Text {
            Layout.fillWidth: true
            text: box.draft.outdated || ""
            wrapMode: Text.Wrap
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.waiting
        }
    }
    RowLayout {
        visible: !!box.draft.error
        Layout.fillWidth: true
        spacing: Theme.s(6)
        PIcon { name: "warning-circle"; size: 14; color: Theme.failed; Layout.alignment: Qt.AlignTop; Layout.topMargin: Theme.s(1) }
        TextEdit {
            Layout.fillWidth: true
            readOnly: true
            selectByMouse: true
            text: box.draft.error || ""
            wrapMode: Text.Wrap
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.failed
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s(10)
        Text {
            Layout.fillWidth: true
            text: box.draft.hint || ""
            elide: Text.ElideRight
            font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
        }
        QuietButton {
            text: S.t("Cancel")
            enabled: !box.draft.sending
            onClicked: box.cancel()
        }
        // Send: the primary colours and the paper plane.
        Rectangle {
            readonly property bool on: !!box.draft.canSend || (pushText.running && area.text.trim().length > 0 && box.draft.editable !== false)
            implicitWidth: sendRow.implicitWidth + Theme.s(24)
            implicitHeight: sendRow.implicitHeight + Theme.s(10)
            radius: 8
            color: Qt.alpha(Theme.primary, sendArea.containsMouse && on ? 0.88 : 1)
            opacity: on || box.draft.sending ? 1 : 0.45
            Row {
                id: sendRow
                anchors.centerIn: parent
                spacing: Theme.s(6)
                QQC2.BusyIndicator { visible: !!box.draft.sending; running: visible; width: Theme.s(14); height: width; anchors.verticalCenter: parent.verticalCenter }
                PIcon { visible: !box.draft.sending; name: "paper-plane-right"; size: 14; color: Theme.primaryForeground; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: box.draft.send || S.t("Send")
                    font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
                    color: Theme.primaryForeground
                }
            }
            Tip {
                id: sendArea
                anchors.fill: parent
                text: S.t("Send (↩)")
                acceptedButtons: Qt.LeftButton
                cursorShape: parent.on ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (parent.on) box.send()
            }
        }
    }
}
