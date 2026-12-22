import Foundation
import Testing
@testable import AgentBoardCore

private func data(_ s: String) -> Data { Data(s.utf8) }
private let REF = "orca_session_id:d47977ce-dcba-4161-94b0-775012dd5173"

// Answers captured from `orca agent send --json` and `orca agent wait --json` on throwaway chats (trimmed).
private let ACCEPTED = """
{"id":"bb0241c1","ok":true,"result":{"status":"accepted","receipt":{"v":1,"kind":"chat","orcaSessionId":"d47977ce",
 "requestId":"6d0d0581-7788-49ce-a076-0e5cb8fb2424","delivery":"admitted_submitted","chat":{"fence":2}},
 "mutation":{"requestId":"6d0d0581-7788-49ce-a076-0e5cb8fb2424","replayed":false}},"_meta":{"runtimeId":"r"}}
"""
private let QUEUED = """
{"id":"x","ok":true,"result":{"status":"accepted","receipt":{"v":1,"kind":"chat","requestId":"76a1b428-9988-4a5d-9fbe-cca820a234f9",
 "delivery":"admitted_queued"},"mutation":{"requestId":"76a1b428-9988-4a5d-9fbe-cca820a234f9","replayed":false}}}
"""
private let REPLAYED = """
{"id":"y","ok":true,"result":{"status":"accepted","receipt":{"requestId":"6d0d0581","delivery":"admitted_submitted"},
 "mutation":{"requestId":"6d0d0581","replayed":true}}}
"""
private let UNKNOWN_AGENT = """
{"id":"z","ok":false,"error":{"code":"agent_unknown","message":"No agent orca_session_id:0000 on this Orca.","data":{"effectsApplied":false}}}
"""
private let NOT_REPLAYABLE = """
{"id":"z","ok":false,"error":{"code":"retry_not_replayable","message":"Mutation request 1111 has no receipt to replay; it may already have taken effect, so it was not run again.",
 "data":{"requestId":"1111","reason":"receipt_absent","effectsApplied":false}}}
"""
private let MISMATCH = """
{"id":"z","ok":false,"error":{"code":"request_mismatch","message":"Mutation request 6d0d was already used with different input.",
 "data":{"orchestrationRequestId":"6d0d"}}}
"""
private let LOST_WITH_ID = """
{"id":"z","ok":false,"error":{"code":"runtime_unavailable","message":"The connection closed before the answer.","data":{"requestId":"abcd-1234"}}}
"""

@Suite struct ReplySendArgsTests {
    @Test func localSendHasNoEnvironment() {
        #expect(sendArgs(ref: REF, text: "Option 2", env: "local") == ["agent", "send", "--id=\(REF)", "--text=Option 2"])
        #expect(sendArgs(ref: REF, text: "ok", env: "") == ["agent", "send", "--id=\(REF)", "--text=ok"])
    }

    @Test func pairedHostSendsWithItsEnvironment() {
        #expect(sendArgs(ref: REF, text: "yes, merge", env: "CachyOS")
                == ["agent", "send", "--id=\(REF)", "--text=yes, merge", "--environment", "CachyOS"])
    }

    @Test func neverNowAndDashesStayText() {
        // A reply that looks like a flag is still one --text= value, never --now.
        let a = sendArgs(ref: REF, text: "--now", env: "Winboat")
        #expect(a.contains("--text=--now"))
        #expect(!a.contains("--now"))
        #expect(sendArgs(ref: REF, text: "line 1\nline 2", env: "local")[3] == "--text=line 1\nline 2")
    }

    @Test func retryRequestReplaysTheSameSend() {
        #expect(sendArgs(ref: REF, text: "Option 2", env: "local", retryRequest: "6d0d")
                == ["agent", "send", "--id=\(REF)", "--text=Option 2", "--retry-request", "6d0d"])
        #expect(sendArgs(ref: REF, text: "x", env: "CachyOS", retryRequest: "r1").suffix(4) == ["--environment", "CachyOS", "--retry-request", "r1"])
        #expect(!sendArgs(ref: REF, text: "x", env: "local", retryRequest: "").contains("--retry-request"))
    }

    @Test func waitArgsOnTheSameHostWithAClampedTimeout() {
        #expect(waitArgs(requestId: "r1", env: "local", timeout: 15) == ["agent", "wait", "r1", "--timeout", "15"])
        #expect(waitArgs(requestId: "r1", env: "CachyOS", timeout: 9000) == ["agent", "wait", "r1", "--timeout", "600", "--environment", "CachyOS"])
        #expect(waitArgs(requestId: "r1", env: "local", timeout: 0)[4] == "1")
    }

    @Test func emptyOrBlankTextCannotBeSent() {
        #expect(replyText("") == nil)
        #expect(replyText("  \n\t ") == nil)
        #expect(replyText("  yes\n") == "yes")
    }
}

@Suite struct ReplyParseTests {
    @Test func acceptedAndQueued() {
        #expect(parseSendResult(stdout: data(ACCEPTED)) == .accepted(requestId: "6d0d0581-7788-49ce-a076-0e5cb8fb2424", queued: false))
        #expect(parseSendResult(stdout: data(QUEUED)) == .accepted(requestId: "76a1b428-9988-4a5d-9fbe-cca820a234f9", queued: true))
        #expect(parseSendResult(stdout: data(REPLAYED)) == .accepted(requestId: "6d0d0581", queued: false))
    }

    @Test func refusalsAreFailuresThatSentNothing() {
        #expect(parseSendResult(stdout: data(UNKNOWN_AGENT)) == .failed("No agent orca_session_id:0000 on this Orca."))
        if case .failed = parseSendResult(stdout: data(MISMATCH)) {} else { Issue.record("request_mismatch is a failure") }
        let other = #"{"ok":true,"result":{"status":"refused"}}"#
        if case .failed(let m) = parseSendResult(stdout: data(other)) { #expect(m.contains("refused")) } else { Issue.record("not accepted") }
    }

    @Test func lostAnswers() {
        // No answer at all: may have been sent, and there is no id to replay.
        #expect(parseSendResult(stdout: Data(), timedOut: true) == .lost("Orca did not answer in time.", requestId: nil))
        #expect(parseSendResult(stdout: Data(), stderr: data("socket hang up\n")) == .lost("socket hang up", requestId: nil))
        // A failure carrying the request id that doesn't say nothing happened: replayable.
        #expect(parseSendResult(stdout: data(LOST_WITH_ID)) == .lost("The connection closed before the answer.", requestId: "abcd-1234"))
        // A replay Orca can't run: nobody can tell, no retry id.
        if case .lost(_, let rid) = parseSendResult(stdout: data(NOT_REPLAYABLE)) { #expect(rid == nil) } else { Issue.record("uncertain") }
    }

    @Test func waitStatuses() {
        func w(_ r: String) -> WaitResult? { parseWaitResult(stdout: data(#"{"ok":true,"result":\#(r)}"#)) }
        #expect(w(#"{"requestId":"r","status":"done","turn":"own","outcome":"success"}"#) == .done(outcome: "success"))
        #expect(w(#"{"status":"timed_out","stage":"queued"}"#) == .timedOut(queued: true))
        #expect(w(#"{"status":"timed_out","stage":"running"}"#) == .timedOut(queued: false))
        #expect(w(#"{"status":"shared"}"#) == .shared)
        #expect(w(#"{"status":"unproven","reason":"receipt_unavailable"}"#) == .unproven)
        #expect(w(#"{"status":"fenced"}"#) == .fenced)
        #expect(w(#"{"status":"refused"}"#) == .refused)
        #expect(w(#"{"status":"later"}"#) == .unknown("later"))
        #expect(parseWaitResult(stdout: data(UNKNOWN_AGENT)) == nil)
        #expect(parseWaitResult(stdout: Data()) == nil)
        #expect(WaitResult.timedOut(queued: true).queued && !WaitResult.timedOut(queued: true).taken)
        #expect(WaitResult.done(outcome: "failure").taken && WaitResult.shared.taken && WaitResult.timedOut(queued: false).taken)
        #expect(WaitResult.refused.notDelivered && WaitResult.fenced.notDelivered && !WaitResult.unproven.notDelivered)
    }
}

@Suite struct ReplyCardsTests {
    let w = BoardWorkspace(id: "Local|w", selector: "id:w", agents: [])
    func agent(_ state: AgentState, kind: AgentKind = .chat, session: String? = "s1", unread: Bool = false,
               outcome: String? = nil, interrupted: Bool = false) -> BoardAgent {
        BoardAgent(id: "Local|w|s1", orcaSessionId: session, kind: kind, state: state, outcome: outcome, interrupted: interrupted, unread: unread)
    }

    @Test func whichCardsGetAReply() {
        #expect(replyAffordance(agent(.done, kind: .terminal, unread: true), w) == .none, "terminals are refused")
        #expect(replyAffordance(agent(.waiting, session: nil), w) == .none, "no Orca session id")
        #expect(replyAffordance(agent(.waiting), w) == .answerInOrca, "needs you: a reply would only queue")
        #expect(replyAffordance(agent(.blocked), w) == .answerInOrca)
        #expect(replyAffordance(agent(.done, unread: true), w) == .reply, "asked and stopped")
        #expect(replyAffordance(agent(.done), w) == .menu, "read")
        #expect(replyAffordance(agent(.working), w) == .menu)
        #expect(replyAffordance(agent(.done, unread: true, outcome: "failure"), w) == .menu, "failed")
        #expect(replyAffordance(agent(.done, unread: true, interrupted: true), w) == .menu, "interrupted")
        // The workspace's unread flag counts for its newest chat only.
        var uw = w; uw.unread = true
        let a = agent(.done); uw.agents = [a]
        #expect(replyAffordance(a, uw) == .reply)
        uw.agents = [BoardAgent(id: "newer", orcaSessionId: "s2", kind: .chat), a]
        #expect(replyAffordance(a, uw) == .menu)
    }

    @Test func aGroupMembersChatTakesNoReply() {
        for session in ["bot-group-member-1", "orca_session_id:bot-group-member-1"] {
            let a = agent(.done, session: session, unread: true)
            #expect(isGroupMember(a.orcaSessionId) && !canReply(a) && replyAffordance(a, w) == .none)
            #expect(replyAffordance(agent(.waiting, session: session), w) == .answerInOrca, "its prompts are still answered")
            var book = SuggestionBook()
            book.apply(session, .set(id: "p", text: "go"), now: 0)
            #expect(book.suggestion(for: a) == nil)
        }
        #expect(!isGroupMember(nil) && !isGroupMember("orca_session_id:s1"))
    }

    @Test func menuAndKeyForEveryChat() {
        #expect(canReply(agent(.working)) && canReply(agent(.waiting)) && canReply(agent(.done)))
        #expect(!canReply(agent(.done, kind: .terminal)) && !canReply(agent(.done, session: "  ")))
        #expect(replyQueuesBehindPrompt(agent(.waiting)) && replyQueuesBehindPrompt(agent(.blocked)) && !replyQueuesBehindPrompt(agent(.done)))
    }
}

@Suite struct ReplyDraftTests {
    @Test func onlyAnExplicitSendWithText() {
        var d = ReplyDraft()
        #expect(!d.canSend && d.request(ref: REF, env: "local") == nil)
        d.text = "   \n"
        #expect(!d.canSend)
        d.text = "  Option 2\n"
        #expect(d.request(ref: REF, env: "local")?.args == sendArgs(ref: REF, text: "Option 2", env: "local"))
        d.sending = true
        #expect(!d.canSend && !d.editable, "one send at a time")
    }

    @Test func acceptedClosesTheField() {
        var d = ReplyDraft(text: "yes"); d.sending = true
        let ok1 = d.finish(.accepted(requestId: "r", queued: false), sentText: "yes")
        #expect(ok1)
        #expect(d.error == nil && !d.sending)
    }

    @Test func failureKeepsTheText() {
        var d = ReplyDraft(text: "please merge"); d.sending = true
        let ok2 = d.finish(.failed("No agent"), sentText: "please merge")
        #expect(!ok2)
        #expect(d.text == "please merge" && d.error == "No agent" && d.editable && d.pendingRetry == nil)
    }

    @Test func lostAnswerRetriesWithTheSameRequestAndText() {
        var d = ReplyDraft(text: "Option 2"); d.sending = true
        let ok3 = d.finish(.lost("closed", requestId: "abcd"), sentText: "Option 2")
        #expect(!ok3)
        #expect(d.pendingRetry == PendingRetry(requestId: "abcd", text: "Option 2"))
        #expect(!d.editable && d.canSend && d.text == "Option 2")
        #expect(d.error?.contains("never sends it twice") == true)
        // The retry replays exactly what was sent, even if the field's text changed meanwhile.
        d.text = "something else"
        let r = d.request(ref: REF, env: "CachyOS")
        #expect(r?.args == sendArgs(ref: REF, text: "Option 2", env: "CachyOS", retryRequest: "abcd"))
        #expect(r?.text == "Option 2")
        // A replay Orca can't run: the retry ends, the text stays, the person decides.
        let ok4 = d.finish(.lost("no receipt", requestId: nil), sentText: "Option 2")
        #expect(!ok4)
        #expect(d.pendingRetry == nil && d.editable && d.text == "something else")
        #expect(d.error?.contains("check the chat") == true)
    }

    @Test func retryThatAccepts() {
        var d = ReplyDraft(text: "go")
        d.finish(.lost("closed", requestId: "abcd"), sentText: "go")
        let ok5 = d.finish(.accepted(requestId: "abcd", queued: false), sentText: "go")
        #expect(ok5)
        #expect(d.pendingRetry == nil)
    }
}

@Suite struct ReplyMarkTests {
    @Test func sentShowsBrieflyQueuedStays() {
        let sent = ReplyMark(at: NOW, queued: false, requestId: "r")
        #expect(sent.visible(now: NOW + 5_000) && !sent.visible(now: NOW + REPLY_SENT_MS))
        let queued = ReplyMark(at: NOW, queued: true, requestId: "r")
        #expect(queued.visible(now: NOW + 10 * MIN) && !queued.visible(now: NOW + 31 * MIN))
    }

    @Test func queuedUntilATurnTakesIt() {
        var m = ReplyMark(at: NOW, queued: false, requestId: "r")
        m.apply(.timedOut(queued: true), now: NOW + 15_000)
        #expect(m.queued && m.at == NOW, "submitted, but the wait says it is still queued")
        m.apply(.timedOut(queued: true), now: NOW + 75_000)
        #expect(m.queued)
        m.apply(.done(outcome: "success"), now: NOW + 90_000)
        #expect(!m.queued && m.at == NOW + 90_000, "Sent from the moment a turn took it")
        var s = ReplyMark(at: NOW, queued: false, requestId: "r")
        s.apply(.done(outcome: "success"), now: NOW + 9_000)
        #expect(s == ReplyMark(at: NOW, queued: false, requestId: "r"))
    }
}
