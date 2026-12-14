import Foundation
import Testing
@testable import OrcaLink

// Fixtures: frames of `agentSession.subscribe` captured from a real host on a throwaway chat (paths and the skills
// list scrubbed).
@Suite struct AgentSessionTests {
    static func fixture(_ name: String) -> LinkJSON {
        let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
        return LinkJSON(try! JSONSerialization.jsonObject(with: Data(contentsOf: url)))
    }

    // Expected values computed with Orca's algorithm (sorted keys, JSON.stringify escapes) in Node.
    @Test func fingerprintMatchesOrcas() {
        let sid = "c68c0ba4-ed65-4627-9516-c9623f53e29f"
        let fields: [String: Any] = [
            "body": ["kind": "message", "role": "user", "blocks": [["type": "text", "text": "Olá \"mundo\"\n\ttab\u{1} / é 😀"]]],
            "delivery": "queue-if-active",
        ]
        #expect(ChatFingerprint.canonical(["method": "agentSession.send", "sessionId": sid, "fields": fields])
            == #"{"fields":{"body":{"blocks":[{"text":"Olá \"mundo\"\n\ttab\u0001 / é 😀","type":"text"}],"kind":"message","role":"user"},"delivery":"queue-if-active"},"method":"agentSession.send","sessionId":"c68c0ba4-ed65-4627-9516-c9623f53e29f"}"#)
        #expect(ChatFingerprint.of(method: "agentSession.send", sessionId: sid, fields: fields)
            == "8b18e5eb99dcb63ead3a63808f8001805385a50c8b8f92dcb56cfb3494114836")
        #expect(ChatFingerprint.of(method: "agentSession.respondTo:approval", sessionId: sid,
                                   fields: ["itemId": "x", "expectedRevision": 2, "optionId": "allow"])
            == "16b7d8847c56898e52b75b042b1b0f3d458d2835f5eb300aba47c17e7ce21206")
    }

    @Test func operationIdsLookLikeOrcas() {
        #expect(ChatFingerprint.operationId().range(of: #"^\d{13}-[0-9a-f]{32}$"#, options: .regularExpression) != nil)
    }

    @Test func snapshotBecomesAPage() throws {
        guard case .page(let p) = ChatFrame(Self.fixture("chat-snapshot")) else { Issue.record("not a page"); return }
        #expect(p.fence == 3 && !p.working && !p.hasOlder && p.queued == [])
        let kinds = p.items.map(\.kind)
        #expect(kinds.contains("message") && kinds.contains("tool-call") && kinds.contains("approval") && kinds.contains("question") && kinds.contains("turn"))

        let user = try #require(p.items.first { $0.role == "user" })
        #expect(user.text?.hasPrefix("Run the shell command") == true && user.turn == nil)

        let bash = try #require(p.items.first { $0.name == "Bash" })
        #expect(bash.summary == "ls -la" && bash.state == "completed" && bash.output?.contains("README.md") == true && bash.turn != nil)

        let write = try #require(p.items.first { $0.name == "Write" })
        #expect(write.edits == [ChatEdit(path: "/tmp/ab-chat-throwaway/notes.md", patch: write.edits?.first?.patch ?? "")])
        #expect(write.edits?.first?.added == 5 && write.edits?.first?.removed == 0)

        let approval = try #require(p.items.first { $0.kind == "approval" })
        #expect(approval.title == "Allow Bash?" && approval.resolution == "resolved" && approval.picked == ["allow"])
        #expect(approval.options?.map(\.id) == ["allow", "allowForSession", "deny"] && approval.options?.last?.intent == "reject_once")

        let question = try #require(p.items.first { $0.kind == "question" })
        #expect(question.questions?.first?.options.map(\.label) == ["Red", "Green", "Blue"])
        #expect(question.questions?.first?.freeText == true && question.picked == ["q1:choice-2"])

        let turn = try #require(p.items.first { $0.kind == "turn" })
        #expect(turn.state == "completed" && turn.startedAt != nil && turn.endedAt! > turn.startedAt!)

        let reasoning = try #require(p.items.first { $0.role == "reasoning" })
        #expect(reasoning.state == "completed")
    }

    @Test func liveBatchCarriesGrowingText() throws {
        guard case .batch(let items, let removed, let fence, let queued, let working) = ChatFrame(Self.fixture("chat-batch-live")) else {
            Issue.record("not a batch"); return
        }
        let reply = try #require(items.first)
        #expect(reply.role == "assistant" && reply.rev == 1 && (reply.text?.count ?? 0) > 0)
        #expect(removed.isEmpty && fence != nil && queued == nil && working == true)
    }

    @Test func queuedMessagesAreListed() {
        guard case .batch(_, _, _, let queued, _) = ChatFrame(Self.fixture("chat-batch-queued")) else { Issue.record("not a batch"); return }
        #expect(queued == [ChatQueued(LinkJSON(["messageId": "1797266642482-f04fc5c3073341299cb636c1a5fafed6",
                                                "body": ["blocks": [["type": "text", "text": "Queued: say hi after."]]]]))])
        #expect(queued?.first?.text == "Queued: say hi after.")
    }

    @Test func editsCountLines() {
        let e = ChatEdit.of(tool: "Edit", input: LinkJSON(["file_path": "a.swift", "old_string": "x\ny", "new_string": "x\nz\nw"]))
        #expect(e?.added == 3 && e?.removed == 2 && e?.patch == "-x\n-y\n+x\n+z\n+w")
        #expect(ChatEdit.of(tool: "Bash", input: LinkJSON(["command": "ls"])) == nil)
        let d = ChatItem(LinkJSON(["itemId": "d", "body": ["kind": "diff", "path": "2 files", "paths": ["a.txt", "b.txt"],
                                                         "patch": ["head": "diff --git a/a.txt b/a.txt\n+one\ndiff --git a/b.txt b/b.txt\n-two\n+2", "truncated": false]]]))
        #expect(d.edits?.map(\.path) == ["a.txt", "b.txt"] && d.edits?.map(\.added) == [1, 1] && d.edits?.map(\.removed) == [0, 1])
    }

    @Test func writesReadRefusals() {
        guard case .refused(let code, let m) = ChatWrite(LinkJSON(["ok": false, "refusal": ["code": "agent_session_conflict", "message": "Busy."]])) else {
            Issue.record("not refused"); return
        }
        #expect(code == "agent_session_conflict" && m == "Busy.")
        guard case .accepted(let v) = ChatWrite(LinkJSON(["ok": true, "value": ["cancelled": true]])) else { Issue.record("not accepted"); return }
        #expect(v["cancelled"].isTrue)
    }

    @Test func effortFollowsTheCurrentModel() {
        let levels: [[String: Any]] = [["value": "max", "label": "Max"], ["value": "default", "label": "Default"], ["value": "turbo", "label": "Turbo"],
                                       ["value": "low", "label": "Low"], ["value": "high", "label": "High"]]
        let o = ChatOptions(LinkJSON(["current": ["model": "a", "reportedEffort": "high"],
                                      "models": [["id": "a", "label": "A", "efforts": levels], ["id": "b", "label": "B", "efforts": []]]]), permissionModes: false)
        #expect(o.efforts.map(\.value) == ["low", "turbo", "high", "max", "default"] && o.effort == "high")
        let picked = ChatOptions(LinkJSON(["current": ["model": "a", "effort": "max"], "models": [["id": "a", "efforts": [], "chatEfforts": levels]]]), permissionModes: false)
        #expect(picked.effort == "max" && picked.efforts.count == 5)
        let none = ChatOptions(LinkJSON(["current": ["model": "b", "effort": "high"], "models": [["id": "b", "label": "B", "efforts": []]]]), permissionModes: false)
        #expect(none.efforts.isEmpty && none.effort == nil)
        #expect(ChatOptions(LinkJSON(["current": ["model": "a"], "models": [["id": "a", "efforts": levels, "defaultEffort": "low"]]]), permissionModes: false).effort == "low")
    }
}
