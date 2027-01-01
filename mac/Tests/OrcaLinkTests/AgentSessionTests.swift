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

    /// Two mails another chat sent this one with `orca orchestration send` (a `worker_done` Orca rejected for its
    /// missing task id, and a question): `role` `user`, told apart by the body's `from`.
    @Test func agentMailCarriesItsSenderAndFields() throws {
        guard case .page(let p) = ChatFrame(Self.fixture("chat-agent-mail")) else { Issue.record("not a page"); return }
        let mails = p.items.filter { $0.from != nil }
        #expect(mails.count == 2 && mails.allSatisfy { $0.role == "user" && $0.from?.kind == "mail" })
        let sender = try #require(mails.first?.from?.senders.first)
        #expect(sender.address == "orca_session_id:00000005-0000-4000-8000-000000000005" && sender.agent == "claude")
        #expect(sender.name == "This is a throwaway test chat. Run exactly…" && sender.bot == nil)

        let done = try #require(mails.first { $0.from?.mail?.first?.type == "worker_done" }?.from?.mail?.first)
        #expect(done.subject == "Rejected worker_done: Probe: the stream ends when the phone sleeps")
        #expect(done.body.hasPrefix("Orca rejected this worker_done") && done.body.contains("```\n{"))
        #expect(done.from == sender.address)

        let question = try #require(mails.first { $0.from?.mail?.first?.type == "question" }?.from?.mail?.first)
        #expect(question.subject == "Which colour for the agent row?" && question.body == "Blue or olive?")
        // What the person typed has no `from`.
        #expect(p.items.filter { $0.role == "reasoning" }.allSatisfy { $0.from == nil })
    }

    /// Shapes the fixtures don't hold, as Orca writes them: a Dispatch's task, a bot's mail, an automation's run, a
    /// kind this build can't read, a cut message, and the person's own message.
    @Test func agentMessageKinds() throws {
        func item(_ body: [String: Any], shortened: Bool = false) -> ChatItem {
            ChatItem(LinkJSON(["itemId": "i", "revision": 0, "sequence": 1, "observedAt": 1, "shortened": shortened,
                               "body": body.merging(["kind": "message", "role": "user"]) { a, _ in a }]))
        }
        let party: [String: Any] = ["address": "dispatch:d1", "terminalHandle": NSNull(), "orcaSessionId": NSNull()]
        let task = item(["blocks": [["type": "text", "text": "Fix it"]],
                         "from": ["kind": "agent", "senders": [["party": party, "name": NSNull(), "agent": "unknown"]],
                                  "orchestration": ["message": "task", "runId": "r", "taskId": "t", "dispatchId": "d"]]])
        #expect(task.from == ChatFrom(kind: "task", senders: [ChatSender(address: "dispatch:d1")]))

        let bot = item(["blocks": [["type": "text", "text": "hi"]],
                        "from": ["kind": "agent", "senders": [["party": party, "name": "Owl", "bot": true, "botAvatar": "mascot:A1"]],
                                 "orchestration": ["message": "something-newer"]]])
        #expect(bot.from?.kind == "agent" && bot.from?.senders.first?.bot == true && bot.from?.senders.first?.avatar == "mascot:A1")

        let run = item(["blocks": [["type": "text", "text": "Check the build\n\nEvent"]], "origin": "automation-run",
                        "automationRun": ["runId": "run_1", "automation": ["id": "a", "name": "Nightly check"], "instructionsLength": 15]])
        #expect(run.from == ChatFrom(kind: "automation", senders: [], name: "Nightly check"))

        // A cut copy: the ranges reach past its end; what is there is kept.
        let text = "──── From: X (x) (status) ────\nSubject: Re: Re: Hello\nA long bo…"
        let u = Array(text.utf16).count
        let cut = item(["blocks": [["type": "text", "text": text]],
                        "from": ["kind": "agent", "senders": [["party": party, "name": "W"]],
                                 "orchestration": ["message": "mail-notice", "mailbox": "m", "dispatchId": NSNull(),
                                                   "messages": [["messageId": "m1", "runId": "r", "from": "x",
                                                                 "content": ["subject": [40, 53], "body": [54, u + 40]]]]]]], shortened: true)
        #expect(cut.from?.mail == [ChatMail(from: "x", type: "status", subject: "Re: Hello", body: "A long bo")])

        // Two senders at one address (a reused terminal): the host says which one wrote the mail.
        let reused = item(["blocks": [["type": "text", "text": text]],
                           "from": ["kind": "agent", "senders": [["party": party, "name": "W"], ["party": party, "name": "V"]],
                                    "orchestration": ["message": "mail-notice", "messages": [["messageId": "m1", "runId": "r", "from": "x", "senderIndex": 1]]]]])
        #expect(reused.from?.mail?.first?.sender == 1)

        #expect(item(["blocks": [["type": "text", "text": "mine"]]]).from == nil)
    }

    /// What a rewind needs of a page: its epoch, the person's own messages, and each turn's opener.
    @Test func aPageSaysWhatARewindMayTake() throws {
        guard case .page(let p) = ChatFrame(Self.fixture("chat-snapshot")), case .page(let mail) = ChatFrame(Self.fixture("chat-agent-mail")) else { Issue.record("not a page"); return }
        #expect(p.epoch == "6efecc36-c240-42c5-99bb-30a765bcfe33")
        #expect(p.items.filter { $0.role == "user" }.map(\.rewindable) == [true, true])
        #expect(p.items.first { $0.kind == "turn" }?.opener?.hasPrefix("claude:") == true)
        #expect(mail.items.filter { $0.from != nil }.allSatisfy { $0.rewindable == nil }, "another agent's message isn't the person's to take back")
        func item(_ body: [String: Any]) -> ChatItem { ChatItem(LinkJSON(["itemId": "i", "revision": 0, "sequence": 1, "observedAt": 1, "body": body])) }
        #expect(item(["kind": "message", "role": "user", "blocks": [Any](), "command": ["name": "compact"]]).rewindable == nil)
        #expect(item(["kind": "message", "role": "user", "blocks": [["type": "image-ref"]]]).rewindable == nil, "an image that can't come back")
        #expect(item(["kind": "status", "text": "Cleared", "contextClear": ["operationId": "o"]]).rewindFloor == true)
        #expect(item(["kind": "status", "text": "x", "presentation": "forked-from"]).rewindFloor == true)
        #expect(item(["kind": "status", "text": "x"]).rewindFloor == nil)
    }

    /// As a real host answered them on a throwaway chat: a message Claude never took (`/clear` sent as text), and the
    /// `reset` with the new epoch that a rewind to the chat's first message had sent to every stream before.
    @Test func aRejectedMessageIsNoTargetAndARewindResets() throws {
        let f = Self.fixture("chat-rewind")
        guard case .page(let p) = ChatFrame(f["snapshot"]), case .page(let after) = ChatFrame(f["reset"]) else { Issue.record("not a page"); return }
        #expect(p.items.filter { $0.role == "user" }.map { "\($0.text ?? "") \($0.rewindable == true)" } == ["/clear false", "Reply with only the word FOUR. true"])
        #expect(after.items.isEmpty && after.epoch == p.epoch && !after.working && after.fence == 3)
    }

    @Test func aRewindsAnswerIsDoneOrAReason() {
        #expect(ChatRewind(LinkJSON(["ok": true, "value": ["itemId": "i", "epoch": "e2"]])) == ChatRewind())
        #expect(ChatRewind(LinkJSON(["ok": true, "value": ["itemId": "i", "epoch": "e2", "filesRestored": false, "filesRollbackIncomplete": true]]))
            == ChatRewind(filesRestored: false, filesRollbackIncomplete: true))
        #expect(ChatRewind(LinkJSON(["ok": true, "value": ["filesRestored": false, "filesPartlyRestored": ["folder": "/w", "backupDir": "/b"]]])).filesPartlyRestored
            == .init(folder: "/w", backupDir: "/b"))
        #expect(ChatRewind(LinkJSON(["ok": true, "value": ["filesRestored": true, "filesKeptOfUnknownAge": true]])) == ChatRewind(filesRestored: true, filesKept: true))
        func refused(_ r: [String: Any]) -> String? { ChatRewind(LinkJSON(["ok": false, "refusal": r])).refused }
        #expect(refused(["code": "agent_session_operation_invalid", "message": "agent_session_rewind:busy", "details": ["reason": "rewindRefused", "rewindReason": "busy"]]) == "busy")
        #expect(refused(["code": "agent_session_operation_invalid", "rewindReason": "stale-epoch"]) == "stale-epoch", "older hosts put it beside the code")
        #expect(refused(["code": "agent_session_operation_unknown"]) == "outcome-unknown")
        #expect(refused(["code": "structured_agent_session_unsupported"]) == "unsupported")
        #expect(refused(["code": "agent_session_stale_fence"]) == "refused")
        // An agent that can't, one that can, and one whose last rewind the host has yet to settle.
        func offers(_ r: Any) -> Bool { ChatOptions(LinkJSON(["rewind": r]), permissionModes: false).rewind }
        #expect(offers(["supported": true]) && offers(["supported": false, "reason": "outcome-unknown"]))
        #expect(!offers(["supported": false, "reason": "history-not-paginated"]) && !offers(NSNull()))
    }

    @Test func liveBatchCarriesGrowingText() throws {
        guard case .batch(let items, let removed, let fence, let queued, let working, _) = ChatFrame(Self.fixture("chat-batch-live")) else {
            Issue.record("not a batch"); return
        }
        let reply = try #require(items.first)
        #expect(reply.role == "assistant" && reply.rev == 1 && (reply.text?.count ?? 0) > 0)
        #expect(removed.isEmpty && fence != nil && queued == nil && working == true)
    }

    /// What a run's steps showed the agent (the first item captured from a throwaway chat whose agent read a PNG), as Orca draws it under the run: a finished read of an absolute raster
    /// path, else the images a tool returned; never a shell read, a failed or running read, text, SVG or a relative path.
    @Test func toolCallsCarryTheImagesTheyShowed() throws {
        guard case .batch(let items, _, _, _, _, _) = ChatFrame(Self.fixture("chat-batch-images")) else { Issue.record("not a batch"); return }
        let images = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.images ?? []) })
        #expect(images["read-png"] == ["/tmp/ab-inline-throwaway.png"])
        for id in ["read-failed", "read-running", "read-text", "read-relative", "read-svg", "cat-png"] { #expect(images[id] == [], "\(id)") }
        #expect(images["view-file"] == [#"C:\Users\me\shot.WEBP"#])
        let stored = try #require(images["mcp-shot"]?.first)
        #expect(ChatImages.isStored(stored) && !ChatImages.isStored("/tmp/ab-chat-throwaway/shot.png"))
    }

    /// An image too large for one reply comes in parts, every one of the version the first was read from.
    @Test func aLargeImageIsReadInParts() async throws {
        let file = Data((0..<600_000).map { UInt8($0 % 251) })
        var asked: [[String: Any]] = []
        func host(_ ask: [String: Any], size: Int? = nil, snapshot: String = "v1") -> LinkJSON {
            asked.append(ask)
            let at = ask["offset"] as? Int ?? -1, end = min(file.count, at + (ask["length"] as? Int ?? 0))
            return LinkJSON(["snapshot": snapshot, "size": size ?? file.count, "contentBase64": file[at..<end].base64EncodedString(), "bytesRead": end - at, "eof": end == file.count, "mimeType": "image/png"])
        }
        let whole = try #require(try await ChatImages.parts { host($0) })
        #expect(whole.data == file && whole.mime == "image/png")
        #expect(asked.map { $0["expectedSnapshot"] as? String } == [nil, "v1", "v1"])
        #expect(try await ChatImages.parts { host($0, size: 21 * 1024 * 1024) } == nil, "over the most an image may have")
        await #expect(throws: RPCError.self) { _ = try await ChatImages.parts { host($0, snapshot: "v\($0["offset"] ?? "")") } }
    }

    /// The model that answers in place of the chat's: an OMP chat's retry or Claude's fallback; not the same one by its full name.
    @Test func optionsNameTheModelThatAnswersInstead() {
        func answering(_ current: [String: Any]) -> String? {
            ChatOptions(LinkJSON(["current": current, "models": [["id": "opus", "label": "Opus", "resolvedModel": "claude-opus-5-6"]]]), permissionModes: false).answering
        }
        #expect(answering(["model": "opus", "fallbackModel": "claude-sonnet-5-6"]) == "claude-sonnet-5-6")
        #expect(answering(["model": "opus", "answeringModel": "x/y"]) == "x/y")
        #expect(answering(["model": "opus"]) == nil && answering(["model": "opus", "fallbackModel": "claude-opus-5-6"]) == nil)
    }

    /// A start that failed is marked, so it can go once the agent runs; one a setup step fixes is not.
    @Test func aFailedStartIsMarked() {
        func item(_ id: String, _ failure: [String: Any]) -> ChatItem {
            ChatItem(LinkJSON(["itemId": id, "revision": 1, "sequence": 1, "observedAt": 1, "body": ["kind": "status", "text": "Claude didn't start.", "failure": failure]]))
        }
        #expect(item("orca:start-failure%3Ak1", ["kind": "startFailed"]).startFailed == true)
        #expect(item("orca:start-failure%3Ak1", ["kind": "notSignedIn"]).startFailed == nil && item("orca:other", ["kind": "startFailed"]).startFailed == nil)
    }

    @Test func queuedMessagesAreListed() {
        guard case .batch(_, _, _, let queued, _, _) = ChatFrame(Self.fixture("chat-batch-queued")) else { Issue.record("not a batch"); return }
        #expect(queued == [ChatQueued(LinkJSON(["messageId": "1797266642482-f04fc5c3073341299cb636c1a5fafed6",
                                                "body": ["blocks": [["type": "text", "text": "Queued: say hi after."]]]]))])
        #expect(queued?.first?.text == "Queued: say hi after." && queued?.first?.steers == nil)
        // Send now steered it: the host holds it until the running turn takes it in.
        #expect(ChatQueued(LinkJSON(["messageId": "q", "state": "waiting", "steers": true, "body": ["blocks": []]])).steers == true)
        // Given back by the agent, or its send failed: it waits for the person.
        func held(_ q: [String: Any]) -> Bool? { ChatQueued(LinkJSON(q.merging(["messageId": "q"]) { $1 })).held }
        #expect(held(["state": "returned"]) == true && held(["state": "waiting", "paused": true]) == true && held(["state": "waiting"]) == nil)
    }

    /// Send all: the queue's revision and blocker ride on its first card, another agent's mail is marked, and a turn row
    /// carries its own id (what a batch names to join the running turn).
    @Test func queueBatchFieldsAndTurnIds() {
        let head = ChatQueued(LinkJSON(["messageId": "a", "state": "waiting", "batchRevision": "rev-1", "batchBlock": "held",
                                        "body": ["kind": "message", "role": "user", "blocks": [["type": "text", "text": "one"]]]]))
        #expect(head.batchRevision == "rev-1" && head.batchBlock == "held" && head.mail == nil)
        #expect(head.limitHeld == nil && ChatQueued(LinkJSON(["messageId": "l", "limitHeld": true, "body": ["blocks": []]])).limitHeld == true)
        let mail = ChatQueued(LinkJSON(["messageId": "b", "body": ["kind": "message", "role": "user", "blocks": [], "from": ["kind": "agent", "senders": []]]]))
        #expect(mail.mail == true && mail.batchRevision == nil)
        // A send of Orca's own names its automation or workspace; the words written for the agent stay out.
        func own(_ body: [String: Any]) -> ChatQueued { ChatQueued(LinkJSON(["messageId": "o", "limitHeld": true, "body": body.merging(["kind": "message", "role": "user", "blocks": [["type": "text", "text": "[Orca sent this]"]]]) { $1 }])) }
        let run = own(["origin": "automation-run", "automationRun": ["runId": "r", "automation": ["name": "Morning triage"]]])
        #expect(run.orca == "automation-run" && run.text == "Morning triage")
        let took = own(["origin": "took-over", "tookOver": ["workspace": "checkout"]])
        #expect(took.orca == "took-over" && took.text == "checkout" && own(["origin": "card-answer"]).text == "" && mail.orca == nil)
        let turn = ChatItem(LinkJSON(["itemId": "t", "revision": 1, "sequence": 3, "body": ["kind": "turn", "turnId": "run-7", "state": "running"]]))
        #expect(turn.turnId == "run-7" && turn.state == "running")
    }

    /// The batch's fingerprint is Orca's: sha256 of `{fields: {batch}, method, sessionId}` in canonical JSON.
    @Test func sendAllFingerprintCoversTheBatch() {
        let batch: [String: Any] = ["revision": "rev-1", "messageIds": ["a", "b"], "liveTurnId": "run-7"]
        #expect(ChatFingerprint.canonical(["method": ChatMethod.queuedSendAll, "sessionId": "s", "fields": ["batch": batch]])
            == #"{"fields":{"batch":{"liveTurnId":"run-7","messageIds":["a","b"],"revision":"rev-1"}},"method":"agentSession.queuedMessagesSendAll","sessionId":"s"}"#)
    }

    /// A file rewritten whole shows what changed in it, not every line as new, where the host sends the edit's real diff.
    @Test func editsTakeTheHostsDiff() {
        func edit(_ patch: [String: Any]?) -> ChatEdit? {
            var body: [String: Any] = ["kind": "tool-call", "name": "Write", "state": "completed", "input": ["file_path": "a.md", "content": "one\ntwo\nthree\n"]]
            if let patch { body["editPatch"] = patch }
            return ChatItem(LinkJSON(["itemId": "w", "body": body])).edits?.first
        }
        let hunk: [String: Any] = ["oldStart": 1, "oldLines": 3, "newStart": 1, "newLines": 3, "lines": [" one", "--- old", "+two", " three"]]
        let real = edit(["filePath": "/w/a.md", "hunks": [hunk]])
        #expect(real?.path == "/w/a.md" && real?.patch == "@@ -1,3 +1,3 @@\n one\n--- old\n+two\n three")
        #expect(real?.added == 1 && real?.removed == 1 && real?.cut == nil)
        // A cut diff counts the whole edit; one without rows leaves the call's own text to show.
        let cut = edit(["hunks": [hunk], "cut": ["added": 900, "removed": 4]])
        #expect(cut?.path == "a.md" && cut?.added == 900 && cut?.removed == 4 && cut?.cut == true)
        let bare = edit(["hunks": [], "cut": ["added": 7, "removed": 2]])
        #expect(bare?.patch == "+one\n+two\n+three" && bare?.added == 7 && bare?.removed == 2 && bare?.cut == nil)
        #expect(edit(nil)?.added == 3)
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

    /// Orca lists Ultracode as a level for older clients too: shown as one, picking a level would not turn it off.
    @Test func ultracodeIsASwitchBesideTheLevelWhereTheHostSaysSo() {
        func options(_ current: [String: Any], beside: Bool) -> ChatOptions {
            var row: [String: Any] = ["id": "a", "efforts": [["value": "high"], ["value": "xhigh"]], "chatEfforts": [["value": "ultracode"]]]
            if beside { row["ultracodeAtAnyLevel"] = true }
            return ChatOptions(LinkJSON(["current": current.merging(["model": "a"]) { $1 }, "models": [row]]), permissionModes: false)
        }
        let on = options(["effort": "high", "ultracode": true], beside: true)
        #expect(on.efforts.map(\.value) == ["high", "xhigh"] && on.effort == "high" && on.ultracode == true)
        #expect(options(["effort": "high"], beside: true).ultracode == false)
        let saved = options(["effort": "ultracode"], beside: true)
        #expect(saved.effort == "xhigh" && saved.ultracode == true, "a chat saved with it as its level")
        let older = options(["effort": "ultracode"], beside: false)
        #expect(older.efforts.count == 3 && older.effort == "ultracode" && older.ultracode == nil)
    }

    /// Without this the model sheet is a long flat list with every model twice ("Opus" and "Opus 5.6").
    @Test func olderClaudeModelsFold() {
        func listed(_ current: String, _ rows: [(id: String, runs: String?, isDefault: Bool)]) -> [String] {
            ChatOptions(LinkJSON(["current": ["model": current], "models": rows.map { ["id": $0.id, "resolvedModel": $0.runs ?? NSNull(), "isDefault": $0.isDefault] as [String: Any] }]),
                        permissionModes: false).models.map { ($0.older == true ? "-" : "") + $0.value }
        }
        let rows: [(id: String, runs: String?, isDefault: Bool)] = [
            ("claude-opus-5-6", "claude-opus-5-6", true), ("claude-haiku-5-5", "claude-haiku-5-5", false), ("claude-opus-5", "claude-opus-5", false),
            ("claude-haiku-4-5-20251001", "claude-haiku-4-5-20251001", false), ("claude-opus-5[1m]", "claude-opus-5", false),
            ("opus", "claude-opus-5-6", false), ("opusplan", "claude-opus-5-6", false), ("vendor/claude-opus-4", nil, false)]
        #expect(listed("claude-opus-5-6", rows) == ["claude-opus-5-6", "claude-haiku-5-5", "-claude-opus-5", "-claude-haiku-4-5-20251001", "claude-opus-5[1m]",
                                                    "-opusplan", "vendor/claude-opus-4"])
        #expect(listed("opus", rows).contains("-opus")) // the chat's own model stays listed
        // The default stays, however old; a host that doesn't say what its rows run keeps its whole list.
        #expect(listed("x", [("claude-opus-5-6", "claude-opus-5-6", false), ("claude-opus-5", "claude-opus-5", true)]) == ["claude-opus-5-6", "claude-opus-5"])
        #expect(listed("x", [("claude-opus-5-6", nil, false), ("claude-opus-5", nil, false), ("opus", nil, false)]) == ["claude-opus-5-6", "claude-opus-5", "opus"])
    }

    /// The copy a read returned, for when the file is gone: in its own field, or (older hosts) with the tool's images.
    @Test func aReadImageCarriesItsCopy() {
        func read(_ extra: [String: Any], input: [String: Any] = ["file_path": "/tmp/a.png"]) -> ChatItem {
            ChatItem(LinkJSON(["itemId": "r", "body": ["kind": "tool-call", "name": "Read", "state": "completed", "input": input].merging(extra) { $1 }]))
        }
        let copy = "/s/agent-session-attachments/u/a.png"
        for field in ["readImagePaths", "outputImagePaths"] {
            let r = read([field: [copy]])
            #expect(r.images == ["/tmp/a.png"] && r.imageCopy == copy, "\(field)")
        }
        #expect(read([:]).imageCopy == nil)
        let shown = read(["outputImagePaths": [copy]], input: ["command": "shot"])
        #expect(shown.images == [copy] && shown.imageCopy == nil)
    }

    // `agentSession.accountUsage` results in the shapes Orca's host answers (`AgentSessionAccountUsage`).
    @Test func accountUsageReadsTheAccountAndWindowsInOrcasOrder() throws {
        let f = Self.fixture("chat-account-usage")
        let claude = ChatUsage(f["claude"])
        #expect(claude.status == "ok" && claude.provider == "claude" && claude.state == "ok" && claude.error == nil && !claude.payPerUse)
        #expect(claude.account == ChatUsage.Account(kind: "managed", email: "me@example.com", displayName: "Work"))
        // The month was not read; Fable's week has no length and no reset time.
        #expect(claude.windows == [ChatUsage.Window(label: "5h", usedPercent: 41.6, resetsAt: 1765900000000),
                                   ChatUsage.Window(label: "7d", usedPercent: 67, resetsAt: 1766300000000),
                                   ChatUsage.Window(label: "Fable", usedPercent: 18, resetsAt: nil)])

        // Pools first, labelled by their group; the weekly rollup that repeats a pool is left out.
        let agy = ChatUsage(f["antigravity"])
        #expect(agy.windows.map(\.label) == ["Gemini · 5h", "Gemini · 7d"] && agy.windows.map(\.usedPercent) == [12, 30])
        #expect(agy.account?.kind == "billing" && agy.account?.method == "gemini-api-key" && agy.payPerUse && agy.state == "unavailable")

        let unsupported = ChatUsage(f["unsupported"])
        #expect(unsupported.status == "unsupported" && unsupported.reason == "apiKeyAuth" && unsupported.account == nil && unsupported.windows.isEmpty)
        #expect(ChatUsage(f["failed"]).status == "failed")
        // No answer (a refusal, a timeout) and an unknown status read as failed.
        #expect(ChatUsage(LinkJSON(nil)).status == "failed" && ChatUsage(LinkJSON(["status": "later"])).status == "failed")

        #expect(ChatUsage.length(43200) == "30d" && ChatUsage.length(120) == "2h" && ChatUsage.length(20160) == "2wk" && ChatUsage.length(45) == "45m")
        #expect(ChatUsage.pool(LinkJSON(["name": "Flash", "group": "Claude and GPT models", "windowMinutes": 0, "windowName": "Weekly Limit Remaining"])) == "Claude/GPT · Weekly")
        #expect(ChatUsage.pool(LinkJSON(["name": "Composer", "windowMinutes": 43200])) == "Composer")
    }

    @Test func optionsSayWhetherTheChatHasUsage() {
        #expect(ChatOptions(LinkJSON(["current": [:], "accountUsage": true]), permissionModes: false).accountUsage)
        #expect(!ChatOptions(LinkJSON(["current": [:]]), permissionModes: false).accountUsage)
    }
}

// Shapes from Orca's journal schemas and status wire (`agent-session-journal-schemas.ts`, `agent-session-wire.ts`): a
// usage limit, a compaction and a plan can't be brought about on a throwaway chat at will, so these are written by hand.
@Suite struct ChatWatchShapesTests {
    static func item(_ body: [String: Any], turn: String? = "turn-1") -> ChatItem {
        var o: [String: Any] = ["itemId": "i1", "revision": 1, "sequence": 1, "observedAt": 0, "body": body]
        if let turn { o["turnScope"] = ["kind": "turn", "turnItemId": turn] }
        return ChatItem(LinkJSON(o))
    }

    // Expected values from Orca's algorithm (sorted keys, JSON.stringify) in Node: the words are hashed as sent.
    @Test func feedbackAndContinuationAreFingerprinted() {
        let sid = "c68c0ba4-ed65-4627-9516-c9623f53e29f"
        #expect(ChatFingerprint.of(method: "agentSession.respondTo:approval", sessionId: sid,
                                   fields: ["itemId": "x", "expectedRevision": 2, "optionId": "deny", "feedback": "Use the draft flag — then ask me.\n"])
            == "03313b6f2cdb1c39c294730402f60b2e284c94c7b5c15a7a6a7375624ffe2afe")
        #expect(ChatFingerprint.of(method: "agentSession.send", sessionId: sid,
                                   fields: ["body": ["kind": "message", "role": "user", "blocks": [["type": "text", "text": "Continue"]]],
                                            "usageLimitContinuationOfTurnItemId": "turn-1"])
            == "d9640d32535ef061897d80bc9a948afc58b3230545a6c0e879aeddd3d864a700")
    }

    @Test func aPlanApprovalTakesWords() {
        let plan = Self.item(["kind": "approval", "title": "Ready to code?", "toolName": "ExitPlanMode", "declineFeedback": true, "detail": NSNull(),
                              "subject": ["kind": "plan", "text": "## Plan\n\n1. One", "filePath": "~/.claude/plans/p.md"],
                              "options": [["id": "keepPlanning", "label": "No, keep planning", "intent": "reject_once"]],
                              "resolution": ["state": "resolved", "selectedOptionId": "keepPlanning", "feedback": "Split step one.", "resolvedBy": NSNull()]])
        #expect(plan.subject == "plan" && plan.plan == "## Plan\n\n1. One" && plan.planFile == "~/.claude/plans/p.md")
        #expect(plan.declineFeedback == true && plan.feedback == "Split step one." && plan.picked == ["keepPlanning"])
        let plain = Self.item(["kind": "approval", "title": "Allow Bash?", "detail": "{}", "options": [],
                               "resolution": ["state": "pending", "selectedOptionId": NSNull(), "resolvedBy": NSNull()]])
        #expect(plain.subject == nil && plain.plan == nil && plain.declineFeedback == nil && plain.feedback == nil && plain.code == "{}")
    }

    @Test func aSignInRequestCarriesItsPage() {
        let open = Self.item(["kind": "approval", "title": "Sign-in requested", "description": "Sign in to GitHub", "personOnly": true, "detail": NSNull(),
                              "subject": ["kind": "url", "url": "https://github.com/login/device"],
                              "options": [["id": "open", "label": "Open sign-in page"], ["id": "decline", "label": "Decline"]],
                              "resolution": ["state": "pending", "selectedOptionId": NSNull(), "resolvedBy": NSNull()]])
        #expect(open.subject == "url" && open.url == "https://github.com/login/device" && open.urlFinished == nil && open.detail == "Sign in to GitHub")
        #expect(open.options?.map(\.id) == ["open", "decline"] && open.plan == nil)
        let done = Self.item(["kind": "approval", "title": "Sign-in requested", "detail": NSNull(), "options": [],
                              "subject": ["kind": "url", "url": "https://github.com/login/device", "completedAt": 1_797_000_000_000],
                              "resolution": ["state": "resolved", "selectedOptionId": "open", "resolvedBy": NSNull()]])
        #expect(done.urlFinished == true && done.picked == ["open"])
    }

    @Test func stepsSayWhatTheyWereFor() {
        let call = Self.item(["kind": "tool-call", "name": "Bash", "state": "failed", "endedAs": "interrupted",
                              "input": ["command": "swift test", "description": "Run the tests"]])
        #expect(call.description == "Run the tests" && call.summary == "swift test" && call.state == "failed" && call.endedAs == "interrupted")
        // A "description" that is shell, an assignment or a path is no label.
        for d in ["cd x && make", "FOO=1 make", "./run.sh", "ls | wc -l", "  "] {
            #expect(Self.item(["kind": "tool-call", "name": "Bash", "state": "completed", "input": ["command": "x", "description": d]]).description == nil)
        }
    }

    @Test func aReplySentAsAppendsIsWholeAgain() throws {
        func row(_ text: String, append: (Int, String)? = nil, done: Bool = false, epoch: String = "e") -> LinkJSON {
            var body: [String: Any] = ["kind": "message", "role": "assistant", "blocks": [["type": "text", "text": text]]]
            if done { body["completedAt"] = 5 }
            var item: [String: Any] = ["itemId": "a", "revision": 1, "body": body, "turnScope": ["kind": "turn", "turnItemId": "t"]]
            if let append { item["textAppend"] = ["from": append.0, "text": append.1] }
            return LinkJSON(["type": "batch", "batch": ["cursor": ["epoch": epoch, "sequence": 1], "items": [item], "removedItemIds": [String]()]])
        }
        func text(_ f: LinkJSON?) -> String? { if case .batch(let items, _, _, _, _, _)? = f.map(ChatFrame.init) { items.first?.text } else { nil } }
        var a = ChatAppends()
        _ = a.whole(LinkJSON(["type": "snapshot", "page": ["epoch": "e", "items": [Any]()]]))
        #expect(text(a.whole(row("Hi 👋"))) == "Hi 👋")
        #expect(text(a.whole(row("", append: (5, " there")))) == "Hi 👋 there") // from counts UTF-16 units
        #expect(text(a.whole(row("", append: (11, "!"), done: true))) == "Hi 👋 there!")
        #expect(a.whole(row("", append: (12, "?"))) == nil) // finished: nothing is held for it
        // A gap, a new epoch and an ended turn hold nothing to append to either.
        _ = a.whole(row("One"))
        #expect(a.whole(row("", append: (9, "x"))) == nil && a.whole(row("", append: (3, "x"), epoch: "e2")) == nil)
        _ = a.whole(row("One", epoch: "e2"))
        _ = a.whole(LinkJSON(["type": "batch", "batch": ["cursor": ["epoch": "e2"], "items": [["itemId": "t", "body": ["kind": "turn", "state": "completed"]]]]]))
        #expect(a.whole(row("", append: (3, "x"), epoch: "e2")) == nil)
    }

    @Test func aCommandReadsByWhatItRuns() {
        for (command, shown) in [
            ("cd ~/code/shop && npm test", "npm test"),
            ("set -euo pipefail\ncd \"$DIR\"\n# the tests\nnpm test\nnpm run lint", "npm test …"),
            ("export NODE_ENV=test\nDIR=\"$HOME/app\"\nnpm test", "npm test"), ("OUT=$(mktemp)\nnpm test", "OUT=$(mktemp) …"),
            ("swift test \\\n  --filter A", "swift test --filter A"),
            ("cd \"$(git rev-parse --show-toplevel)\" && ls", "cd \"$(git rev-parse --show-toplevel)\" && ls"), // the path runs code
            ("cd ~/code", "cd ~/code"),
            ("# only a comment", "# only a comment"),
        ] { #expect(Self.item(["kind": "tool-call", "name": "Bash", "state": "completed", "input": ["command": command]]).summary == shown) }
    }

    @Test func noticesShownByTheirName() {
        func notice(_ b: [String: Any]) -> String? { Self.item(["kind": "status", "text": "Words"].merging(b) { $1 }).notice }
        let codex: [String: Any] = ["provider": "codex", "kind": "notification:configWarning", "payload": ["head": "{}"]]
        #expect(notice(["providerFrame": codex, "tone": "warning"]) == "configuration")
        #expect(notice(["providerFrame": ["provider": "codex", "kind": "notification:deprecationNotice"]]) == "deprecation")
        #expect(notice(["providerFrame": ["provider": "codex", "kind": "notification:warning"]]) == nil)
        #expect(notice(["failure": ["kind": "sessionNotRestored"]]) == "sessionNotRestored")
        #expect(Self.item(["kind": "status", "text": "x", "failure": ["kind": "providerSafetyStopped"]]).safetyStop == true)
        #expect(notice(["failure": ["kind": "sessionBackendChanged"]]) == "sessionContinued")
        // A failure that carries Codex's frame is still a failure, in full.
        #expect(notice(["providerFrame": codex, "failure": ["kind": "providerUnavailable"]]) == nil && notice([:]) == nil)
    }

    /// Orca mobile 0.0.89: a hook's words, a CLI too old for the model, and people of a chat app.
    @Test func whatAHookSaidAndWhoWroteFromAChatApp() {
        let hook = Self.item(["kind": "status", "tone": "warning", "presentation": "hook-sent-back", "text": "Stop hook feedback: Run the tests before you finish."])
        #expect(hook.notice == "hook" && hook.text == "Run the tests before you finish." && hook.replyEnd == true)
        #expect(Self.item(["kind": "status", "presentation": "hook-sent-back", "text": "Stop hook feedback\nOne\nTwo"]).text == "One\nTwo")
        #expect(Self.item(["kind": "status", "presentation": "hook-sent-back", "text": "Stop hook feedback."]).notice == nil, "no reason: the row's own text")

        let old = Self.item(["kind": "status", "text": "x", "failure": ["kind": "modelUnavailable", "cliTooOld": ["model": "Opus 5.5", "agent": "claude", "minVersion": "2.1.280"]]]).cliTooOld
        #expect(old?.model == "Opus 5.5" && old?.agent == "claude" && old?.needs == "2.1.280")
        #expect(Self.item(["kind": "status", "text": "x", "failure": ["cliTooOld": ["model": "Opus 5.5"]]]).cliTooOld == nil, "Orca's own copy: nothing to update")

        func asker(_ source: String, _ id: String) -> ChatPerson? {
            Self.item(["kind": "message", "role": "user", "blocks": [["type": "text", "text": "hi"]], "asker": ["source": source, "userId": id, "name": "Ana"]]).asker
        }
        #expect(asker("slack", "U1")?.id == "U1" && asker("slack", "U1")?.name == "Ana")
        #expect(asker("plugin", "ana@x_y")?.id == "person:ana%40x%5Fy" && asker("github", "ana") == nil)
        #expect(ChatPage(LinkJSON(["items": [Any](), "askers": [["id": "U1", "name": "Ana"], ["id": "U2"]]])).askers?.map(\.id) == ["U1", "U2"])
    }

    @Test func whatOnlyOrcaOrCodexReadsIsNotShown() {
        let answers = #"<send_user_message_question_reply>[{"question":"Which one?\nA or B","answer":"B"}]</send_user_message_question_reply>"#
        func said(_ s: String) -> String? { Self.item(["kind": "message", "role": "user", "blocks": [["type": "text", "text": s]]]).text }
        #expect(said(answers) == "> Which one?\n> A or B\n\nB")
        #expect(said("<send_user_message_question_reply>[oops") == "<send_user_message_question_reply>[oops")
        #expect(ChatMail.orcasOwn(#"{"workerSettings":{"model":"x"}}"#) && ChatMail.orcasOwn(#"{"botAnswer":true,"requestId":"r"}"#))
        #expect(!ChatMail.orcasOwn(#"{"workerSettings":{},"filesModified":["a"]}"#) && !ChatMail.orcasOwn("not json"), "a sender's own field shows it whole")
        let steer = Self.item(["kind": "status", "text": "codex · reply-boundary", "providerFrame": ["provider": "codex", "kind": "reply-boundary"]])
        #expect(steer.replyEnd == true && steer.text == nil)
        let run = Self.item(["kind": "tool-call", "name": "Bash", "state": "failed", "input": ["command": "x"], "exitCode": 2, "durationMs": 61_000.4])
        #expect(run.exitCode == 2 && run.took == 61_000)
    }

    @Test func theCliUpdateOnOffer() {
        let model: [String: Any] = ["id": "m", "name": "M", "minVersion": "2.0.0"]
        func cli(_ u: [String: Any]) -> ChatCli {
            ChatCli(LinkJSON(["updates": [["agent": "claude", "installedVersion": "1.0.0", "latestVersion": "2.0.0", "models": [model]].merging(u) { $1 }]]), agent: "claude")
        }
        let run = cli(["runnable": true, "command": "claude update"])
        #expect(run.runnable && run.command == nil && run.models.map(\.name) == ["M"] && run.installed == "1.0.0")
        #expect(cli(["runnable": false, "command": "brew upgrade claude"]).command == "brew upgrade claude")
        #expect(cli(["runnable": false, "command": "https://example.com/get"]).url == "https://example.com/get")
        let refused = cli(["runnable": false, "command": "Managed by your company.", "message": "Managed by your company."])
        #expect(refused.why == "Managed by your company." && refused.command == nil)
        let lag = ChatCli(LinkJSON(["updates": [Any](), "channelLags": [["agent": "claude", "installedVersion": "1.0.0", "models": [model], "switchCommand": "npm i -g c@latest"]]]), agent: "claude")
        #expect(lag.command == "npm i -g c@latest" && lag.models.count == 1 && !lag.runnable)
        #expect(ChatCli(LinkJSON(["updates": [Any](), "installed": ["claude": "2.0.0"]]), agent: "claude").installed == "2.0.0")
    }

    /// A provider's event with no words is saved under its own name: nothing to read. Orca's `reply-boundary` ends a reply.
    @Test func anEventWithNoWordsIsNoNote() {
        func row(_ provider: String, _ kind: String, _ text: String, _ more: [String: Any] = [:]) -> ChatItem {
            Self.item(["kind": "status", "text": text, "providerFrame": ["provider": provider, "kind": kind]].merging(more) { $1 })
        }
        let end = row("orca", "reply-boundary", "orca · reply-boundary")
        #expect(end.replyEnd == true && end.text == nil)
        #expect(row("claude", "message:system:status", "claude · message:system:status").text == nil)
        #expect(row("claude", "message:system:status", "Something to read").text == "Something to read")
        #expect(row("codex", "request:tool", "codex · request:tool").text != nil)
        #expect(row("codex", "x", "codex · x", ["tone": "error"]).text != nil && row("codex", "x", "Words").replyEnd == nil)
    }

    /// `latestTurn` names the newest turn even when its record is on an older page; a frame also says how far the journal goes.
    @Test func aFrameNamesTheNewestTurnAndItsPlace() {
        let latest: [String: Any] = ["itemId": "t9", "observedAt": 5000, "turn": ["turnId": "turn-9", "state": "running", "startedAt": 4000, "userItemId": "u"]]
        let snapshot = LinkJSON(["type": "snapshot", "page": ["items": [Any](), "latestTurn": latest, "liveCursor": ["epoch": "e", "sequence": 70]]])
        let turn = ChatHead.turn(snapshot)
        #expect(turn?.id == "t9" && turn?.kind == "turn" && turn?.state == "running" && turn?.startedAt == 4000 && turn?.turnId == "turn-9" && turn?.opener == "u")
        #expect(ChatHead.cursor(snapshot) == ChatCursor(epoch: "e", sequence: 70))
        let batch = LinkJSON(["type": "batch", "latestTurn": latest, "batch": ["items": [Any](), "cursor": ["epoch": "e", "sequence": 71]]])
        #expect(ChatHead.turn(batch)?.id == "t9" && ChatHead.cursor(batch)?.sequence == 71)
        #expect(ChatHead.turn(LinkJSON(["type": "batch", "latestTurn": NSNull()])) == nil)
    }

    @Test func claudesWordsBetweenItsStepsAreNoThought() {
        func row(_ role: String, _ marks: [String?]) -> Bool? {
            Self.item(["kind": "message", "role": role, "blocks": marks.map { m in ["type": "text", "text": "x"].merging(m.map { ["presentation": $0] } ?? [:]) { $1 } }]).narration
        }
        #expect(row("reasoning", ["narration"]) == true)
        #expect(row("reasoning", [nil]) == nil && row("reasoning", ["narration", nil]) == nil && row("reasoning", []) == nil && row("assistant", ["narration"]) == nil)
    }

    @Test func filesABotSentToItsChatApp() {
        func row(_ text: String, _ head: String, kind: String = "bot-sent-files.v1") -> ChatItem {
            Self.item(["kind": "status", "text": text, "providerFrame": ["provider": "orca", "kind": kind, "payload": ["head": head]]])
        }
        let head = #"[{"name":"chart.png","path":"/s/agent-session-attachments/u/chart.png"},{"name":"notes.md"}]"#
        let sent = row("Here it is.\n\nSent chart.png, notes.md", head)
        #expect(sent.text == "Here it is." && sent.sentFiles == [ChatSentFile(name: "chart.png", path: "/s/agent-session-attachments/u/chart.png"), ChatSentFile(name: "notes.md")])
        #expect(row("Sent chart.png, notes.md", head).text == "")
        // A list cut short, or another frame, stays the host's line.
        let cut = row("Sent chart.png", String(head.dropLast(5)))
        #expect(cut.sentFiles == nil && cut.text == "Sent chart.png" && row("Sent chart.png", head, kind: "other").sentFiles == nil)
    }

    @Test func usageLimitAndCompactionRows() {
        let limit = Self.item(["kind": "status", "text": "Claude hit its session limit.",
                               "failure": ["kind": "usageLimitReached", "usageLimit": ["window": "session", "resetsAt": 1_797_000_000_000, "blockers": []]]])
        #expect(limit.limit == ChatLimitHit(window: "session", resetsAt: 1_797_000_000_000) && limit.compaction == nil)
        #expect(Self.item(["kind": "status", "text": "x", "failure": ["kind": "usageLimitReached"]]).limit == ChatLimitHit(window: nil, resetsAt: nil))
        let done = Self.item(["kind": "status", "text": "Context compacted", "presentation": "compaction",
                              "compaction": ["tokensBefore": 182_400, "tokensAfter": 40_100, "idle": true]])
        #expect(done.compaction == ChatCompaction(before: 182_400, after: 40_100, idle: true) && done.limit == nil)
        let failed = Self.item(["kind": "status", "text": "Compaction failed.", "failure": ["kind": "compactionFailed", "detail": "too long"]])
        #expect(failed.compaction == ChatCompaction(failed: true, detail: "too long"))
        // As the host writes it: the words, and whether they are for a person.
        func why(_ audience: String) -> String? {
            Self.item(["kind": "status", "text": "Compaction failed.", "failure": ["kind": "compactionFailed", "detail": ["text": "exhausted", "audience": audience]]]).compaction?.detail
        }
        #expect(why("person") == "exhausted" && why("log") == nil)
        #expect(Self.item(["kind": "status", "text": "Note"]).compaction == nil)
        let plan = Self.item(["kind": "status", "presentation": "plan-document", "text": "- [x] Read\n- [~] Fix"])
        #expect(plan.plan == "- [x] Read\n- [~] Fix" && plan.compaction == nil)
        #expect(Self.item(["kind": "status", "text": "Note"]).plan == nil)
        let turn = Self.item(["kind": "turn", "turnId": "t", "state": "completed", "outcome": "failure", "completedAt": 5], turn: nil)
        #expect(turn.outcome == "failure" && turn.endedAt == 5)
    }

    @Test func theStatusStreamSaysWhereALimitStands() {
        let snapshot = LinkJSON(["type": "snapshot", "sessions": [
            ["sessionId": "a", "workspaceId": "w", "usageLimitContinue": ["turnItemId": "t1", "resetsAt": 1000, "continueAt": 2000,
                                                                        "limitedAccount": "Work", "state": "scheduled"]],
            ["sessionId": "b", "workspaceId": "w", "usageLimitSwitch": ["turnItemId": "t2"]],
            ["sessionId": "c", "workspaceId": "w"],
        ]])
        let news = ChatLimit.changes(snapshot)
        #expect(news.map(\.sessionId) == ["a", "b", "c"])
        let a = try! #require(news[0].limit)
        #expect(a.turnItemId == "t1" && a.resetsAt == 1000 && a.continueAt == 2000 && a.limitedAccount == "Work" && a.state == "scheduled" && a.switching == nil)
        #expect(news[1].limit?.switching == "t2" && news[1].limit?.turnItemId == nil && news[2].limit == nil)
        let status = ChatLimit.changes(LinkJSON(["type": "status", "session": ["sessionId": "a", "usageLimitContinue": ["turnItemId": "t1", "resetsAt": 1000, "switchResetAt": 900, "state": "cancelled"]]]))
        #expect(status.count == 1 && status[0].limit?.state == "cancelled" && status[0].limit?.switchResetAt == 900)
        let removed = ChatLimit.changes(LinkJSON(["type": "removed", "sessionIds": ["a"]]))
        #expect(removed.count == 1 && removed[0].sessionId == "a" && removed[0].limit == nil)
        #expect(ChatLimit.changes(LinkJSON(["type": "end"])).isEmpty)
    }

    @Test func compactingIsTheFramesActivity() {
        #expect(ChatActivity.compacting(LinkJSON(["type": "batch", "activity": ["turnId": "t", "text": "Compacting the conversation"]])) == true)
        #expect(ChatActivity.compacting(LinkJSON(["type": "batch", "activity": ["turnId": "t", "text": "Reading files"]])) == false)
        #expect(ChatActivity.compacting(LinkJSON(["type": "batch", "activity": NSNull()])) == false)
        #expect(ChatActivity.compacting(LinkJSON(["type": "batch"])) == nil)
    }

    @Test func retryIsTheActivitysRetry() {
        let f = LinkJSON(["type": "batch", "activity": ["turnId": "t", "text": "Retrying", "retry": ["kind": "temporary_error", "httpStatus": 502, "attempt": 2,
                                                                                                     "maxAttempts": 10, "retryAt": 1_797_000_008_000, "rawMessage": "Bad gateway"]]])
        #expect(ChatActivity.retry(f) == ChatRetry(kind: "temporary_error", httpStatus: 502, attempt: 2, maxAttempts: 10, retryAt: 1_797_000_008_000))
        #expect(ChatActivity.retry(LinkJSON(["type": "batch", "activity": ["turnId": "t", "text": "x", "retry": ["kind": "rate_limited"]]])) == ChatRetry(kind: "rate_limited"))
        #expect(ChatActivity.retry(LinkJSON(["type": "batch", "activity": ["turnId": "t", "text": "Reading files"]])) == nil)
        #expect(ChatActivity.retry(LinkJSON(["type": "batch", "activity": NSNull()])) == nil)
    }

    @Test func switchDividers() {
        let sw = Self.item(["kind": "status", "presentation": "model-switched", "text": "Switched from Opus 5.5 to Sonnet 5.5",
                            "harnessSwitch": ["fromAgent": "claude", "toAgent": "claude", "fromModel": "claude-opus-5-5", "toModel": "claude-sonnet-5-5",
                                              "toModelLabel": "Sonnet 5.5", "changedBy": ["at": 1_797_000_000_000, "via": "cli", "by": ["kind": "device", "deviceId": "d"]]]])
        #expect(sw.switched?.fromAgent == "claude" && sw.switched?.toModel == "claude-sonnet-5-5" && sw.switched?.fromModelLabel == nil)
        #expect(sw.switched?.toModelLabel == "Sonnet 5.5" && sw.switched?.via == "cli" && sw.switched?.at == 1_797_000_000_000)
        let old = Self.item(["kind": "status", "presentation": "harness-switched", "text": "Switched from Claude to Codex",
                             "harnessSwitch": ["fromAgent": "claude", "toAgent": "codex"]])
        #expect(old.switched?.toAgent == "codex" && old.switched?.at == nil && old.switched?.via == nil && old.text == "Switched from Claude to Codex")
        #expect(Self.item(["kind": "status", "presentation": "harness-switched", "text": "Switched"]).switched == nil)
        #expect(Self.item(["kind": "status", "text": "Note", "harnessSwitch": ["fromAgent": "claude", "toAgent": "codex"]]).switched == nil)
    }

    /// How another host lists this one (`pairedServerAsks.servers`' `serverKey`): Node's sha256 of 32 zero bytes, base64url.
    @Test func hostKeyFingerprintMatchesOrcas() {
        #expect(ChatPeer.fingerprint([UInt8](repeating: 0, count: 32)) == "Zmh6rfhivXdsj8GLjp-OIAiXFIVu4jOzkCpZHQ1fKSU")
    }
}
