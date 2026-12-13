import QtQuick
import QtTest
import AgentBoard
import AgentBoard.Native

TestCase {
    id: tc
    name: "Board"
    width: 480
    height: 800
    when: windowShown

    Component { id: cardC; Card { width: 440; item: ({}) } }
    Component { id: iconC; PIcon {} }
    Component { id: replyC; ReplyBox { width: 400 } }
    Component { id: listC; Repeater { model: Board.items; delegate: Card { width: 440 } } }

    function test_textNeverUnder12() {
        compare(Theme.fs(10), 12)
        compare(Theme.fs(12), 12)
        compare(Theme.fs(14), 14)
    }

    function test_statusLooks() {
        compare(Theme.statusIcon("waiting"), "hand-palm")
        compare(Theme.statusIcon("working"), "circle-notch")
        compare(Theme.statusIcon("done"), "check-circle")
        verify(Qt.colorEqual(Theme.tint("failed"), Theme.failed))
    }

    function test_iconFollowsZoom() {
        const icon = createTemporaryObject(iconC, tc, {name: "gear", size: 16})
        compare(icon.implicitWidth, Math.round(16 * Theme.zoom))
    }

    function test_cardFromEngineState() {
        verify(Board.items.count > 0)
        const first = Board.items.get(0)
        compare(first.kind, "card")
        const card = createTemporaryObject(cardC, tc, {item: first})
        verify(card.implicitHeight > 40)
        compare(card.stop, "card:" + first.id)
        // Answer in Orca shows for a chat that waits on a prompt.
        compare(first.answerInOrca, true)
    }

    function test_replyFieldOnTheCard() {
        const first = Board.items.get(0)
        const item = Object.assign({}, first, {answerInOrca: false, suggestion: "",
            draft: {text: "", rev: 0, editable: true, sending: false, canSend: false, ghost: "Use Stripe", send: "Send",
                    hint: "⇥ accept · ↩ send · esc cancel", placeholder: "Reply to this chat…", focus: 1, selectAll: false}})
        const card = createTemporaryObject(cardC, tc, {item: item})
        const plain = createTemporaryObject(cardC, tc, {item: first})
        verify(card.implicitHeight > plain.implicitHeight + 40, "the reply field adds its height")
    }

    // The field's keys: Tab takes the ghost suggestion, Enter sends (after the typed text), Esc cancels.
    function test_replyFieldKeys() {
        const box = createTemporaryObject(replyC, tc, {agentId: "a1",
            draft: {text: "", rev: 0, editable: true, canSend: false, ghost: "Use Stripe", send: "Send", hint: "", placeholder: ""}})
        const area = findChild(box, "replyArea")
        verify(area)
        area.forceActiveFocus()
        keyClick(Qt.Key_Tab)
        verify(Board.lastSent().indexOf('"type":"reply.acceptGhost"') >= 0, Board.lastSent())
        keyClick(Qt.Key_X)
        keyClick(Qt.Key_Return)
        verify(Board.lastSent().indexOf('"type":"reply.send"') >= 0, Board.lastSent())
        keyClick(Qt.Key_Escape)
        verify(Board.lastSent().indexOf('"type":"reply.cancel"') >= 0, Board.lastSent())
    }

    function test_repeaterOverTheModel() {
        const r = createTemporaryObject(listC, tc)
        compare(r.count, Board.items.count)
    }

    function test_strings() {
        compare(S.t("%d results", [3]), "3 results")
    }
}
