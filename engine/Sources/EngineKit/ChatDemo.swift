import AgentBoardCore
import Foundation
import OrcaLink

/// `--demo`: one invented chat behind every card (a fix, its steps with one that failed and a compaction, a reply with
/// code, a table and file paths, then a turn that waits on a permission and a question, with a queued message), in the
/// host's journal shape so it goes through the same parsing as a real chat. "Checkout redesign" also has background
/// work running: an in-session subagent, a shell command, a monitor and two workers. "Webhook retries" stopped at its
/// session limit (Orca continues it at the reset; the switch turns that off and on), "Coupon codes" waits on a plan
/// and "Search filters" is compacting its context and waits on a sign-in too; "Price check for the promo" works with nothing
/// to answer and two queued messages, which Send all joins to the running turn, after a model switch made from the
/// command line, while its provider retries a dropped connection and its plan shows a running step. "Checkout copy, shorter
/// variant" runs a workflow, and in "Promo banner", idle, a workflow and two subagents have finished. "Webhook retries" is idle, so it
/// can be rewound: to its last message, files too; to its first, the demo refuses. Writes are accepted and a sent message joins the
/// transcript; nothing leaves the engine.
public final class DemoChat: ChatPort, @unchecked Sendable {
    public static let shared = DemoChat()
    /// The board's second machine, for `@`: Release Watcher lives there, and the chat's machine is paired to it.
    static let build = DemoChat()
    private let lock = NSLock()
    private var sent: [[String: Any]] = []
    private var sinks: [UUID: AsyncThrowingStream<ChatFrame, Error>.Continuation] = [:]
    /// Which chat each stream shows: Send all's message goes to its own chat's streams only.
    private var sinkChats: [UUID: String] = [:]
    private var feeds: [UUID: AsyncThrowingStream<[ChatLimitChange], Error>.Continuation] = [:]
    /// Send now took the queued message: it left the queue for the running turn.
    private var steered = false
    /// Send all took the two queued messages of the chat that queues while it works: its one message.
    private var batched: [String: Any]?
    /// The limited chat's automatic continue: on until the person turns it off.
    private var autoContinue = true
    /// The limited chat was rewound to its second message: how many sent messages were there then (they went with it).
    private var rewoundAt: Int?
    /// The chat that hit its session limit, the one waiting on a plan, and the one compacting its context.
    static let limited = "c-hooks", planning = "c-coupons", compacting = "c-filters"
    /// The chat that works with nothing to answer and two messages queued: Send all joins them to the running turn.
    static let batching = "c-price"
    static let batchText = "And add a test for a price of zero."
    /// The chat whose workflow runs, and the idle one whose workflow and subagents finished; when the person last wrote there.
    static let workflow = "c-checkout-copy", finished = "c-promo"
    private var wroteAt: Int64?
    private var cliUpdated = false
    /// When the limited chat's session limit resets: two hours after the engine started, on the minute.
    static let limitReset = Double((now() + 2 * 3_600_000) / 60_000 * 60_000)
    /// A chat brought to life for the Android app's check (`Demo.live`): what it waits on now, and what was picked.
    enum Live: String { case permission, longPermission = "permission-long", question, message, answered, working }
    /// Every chat of the board finished (`Demo.live`'s `rest`): what is brought to life after it is all there is.
    var resting: Bool { lock.withLock { atRest } }
    func rest() { lock.withLock { atRest = true; live = [:] } }
    private var atRest = false
    private var live: [String: (phase: Live, from: Live, pick: String, at: Int64)] = [:]
    /// What the person attached, by the path it got: kept while the demo runs.
    private var uploads: [String: Data] = [:]
    static let queuedText = "Also mention the crash in the changelog."

    static let t0: Int64 = 1_797_000_000_000
    static let turn1 = "demo-turn-1", turn2 = "demo-turn-2"

    static func item(_ id: String, _ seq: Int, _ at: Int64, turn: String?, _ body: [String: Any]) -> [String: Any] {
        var o: [String: Any] = ["itemId": id, "revision": 1, "sequence": seq, "observedAt": t0 + at, "body": body]
        o["turnScope"] = turn.map { ["kind": "turn", "turnItemId": $0] } ?? ["kind": "thread"]
        return o
    }
    static func text(_ role: String, _ s: String) -> [String: Any] { ["kind": "message", "role": role, "blocks": [["type": "text", "text": s]]] }
    static func tool(_ name: String, _ input: [String: Any], _ out: String, state: String = "completed") -> [String: Any] {
        ["kind": "tool-call", "name": name, "input": input, "state": state, "output": ["head": out, "byteLength": out.utf8.count, "truncated": false]]
    }

    /// Orca's orchestration mail as a chat receives it: the header, subject and body in the text, and `from` with the
    /// sender and the subject's and body's UTF-16 ranges.
    static func mail(from sender: [String: Any], type: String, subject: String, body: String) -> [String: Any] {
        let addr = sender["address"] as? String ?? ""
        let head = "──── From: \(addr.uppercased()) (\(addr)) (\(type)) ────\nSubject: "
        let reply = "\n[Reply: orca orchestration reply --id msg_demo --body \"...\"]\n" + String(repeating: "─", count: 60)
        let text = head + subject + "\n" + body + reply
        let s0 = head.utf16.count, s1 = s0 + subject.utf16.count, b0 = s1 + 1, b1 = b0 + body.utf16.count
        var who = sender
        who["party"] = ["address": addr, "terminalHandle": NSNull(), "orcaSessionId": NSNull()]
        return ["kind": "message", "role": "user", "blocks": [["type": "text", "text": text]],
                "from": ["kind": "agent", "senders": [who],
                         "orchestration": ["message": "mail-notice", "mailbox": "demo", "dispatchId": NSNull(),
                                           "messages": [["messageId": "msg_\(type)", "runId": "run_demo", "from": addr,
                                                         "content": ["subject": [s0, s1], "body": [b0, b1]]]]]]]
    }

    static let reply = """
    Fixed. `ProfileList` read `profiles[0]` before it checked the list, so an empty list crashed the page.

    ```swift
    guard let first = profiles.first else { return .empty }
    selection = selection ?? first.id
    // An empty list shows the empty state instead of reading the first profile, which used to crash the page on launch.
    ```

    | File | Change | Lines |
    |---|---|---|
    | `ProfileList.swift` | Guards the empty list before reading the first profile | +4 −1 |
    | `ProfileListTests.swift` | Three new tests: empty, one profile, a removed selection | +38 |

    A note for the team:

    > The profile list no longer crashes when it is empty.
    > Steps to check:
    > 1. Remove every profile
    > 2. Open the list

    The tests pass. What I looked at:

    - the empty state: `docs/screenshots/profiles-empty.png`
    - a walkthrough: `~/Downloads/profiles-walkthrough.webm`
    - the report, in ~/Downloads/profiles-report.pdf
    - the plan: notes/profiles-plan.md
    - the crash log `/tmp/profiles-crash.log`, gone since the fix

    Want me to open a pull request?
    """

    /// The screenshots the demo's agent reads, shown under its steps: the empty state, then the fixed page.
    static let screenshot = "/work/profiles/docs/screenshots/profiles-empty.png"
    static let screenshotFixed = "/work/profiles/docs/screenshots/profiles-fixed.png"
    static let screenshotFixedPNG = DemoFiles.png(width: 300, height: 480)

    /// The chats brought to life, for the board: waiting on their prompt, or working once it is answered.
    var liveStates: [String: (state: AgentState, at: Int64)] {
        lock.withLock { live.filter { $0.value.from != .message }.mapValues { ([.answered, .working].contains($0.phase) ? .working : .waiting, $0.at) } }
    }

    func setLive(_ sessionId: String, _ phase: Live, pick: String = "") {
        lock.withLock {
            let from = phase == .answered ? live[sessionId]?.from ?? .message : phase
            live[sessionId] = (phase, from, pick, Self.now())
        }
        let (page, conts) = (ChatPage(LinkJSON(page(sessionId))), lock.withLock { sinks.filter { sinkChats[$0.key] == sessionId }.map(\.value) })
        for c in conts { c.yield(.page(page)) }
    }

    /// The person answered a live chat's prompt (nil: this chat is not live, the static demo takes it).
    private func answerLive(_ sessionId: String, _ pick: String) -> ChatWrite? {
        guard let l = lock.withLock({ live[sessionId] }) else { return nil }
        guard l.phase != .answered else { return .refused(code: "agent_session_operation_invalid", message: "This prompt was already answered.") }
        setLive(sessionId, .answered, pick: pick)
        return .accepted(LinkJSON([:]))
    }

    /// A live chat: a finished turn that asks, or a running one that waits on a permission or a question.
    private func liveItems(_ sessionId: String, _ base: [[String: Any]]) -> [[String: Any]]? {
        guard let l = lock.withLock({ live[sessionId] }) else { return nil }
        let m: Int64 = 60_000, resolution: [String: Any] = l.phase == .answered
            ? ["state": "resolved", "selectedOptionId": l.pick, "answers": [["questionId": "q1", "optionIds": [Any](), "other": l.pick]]]
            : ["state": "pending", "selectedOptionId": NSNull()]
        if l.from == .working {
            return base + [Self.item("live-ask", 14, l.at - Self.t0, turn: nil, Self.text("user", "Go on with the next step")),
                           Self.item("live-turn", 15, 42 * m, turn: nil, ["kind": "turn", "turnId": "demo-run-3", "state": "running", "startedAt": l.at])]
        }
        if l.from == .message {
            let ask = Self.item("live-\(l.at)", 13, 41 * m, turn: nil, Self.text("assistant", "The CSV importer is ported and its 42 tests pass. PR #71 is ready: should I merge it?"))
            return base + [ask] + (l.phase == .answered ? [Self.item("live-reply", 14, 42 * m, turn: nil, Self.text("user", l.pick))] : [])
        }
        var prompt = Self.prompt(l.from == .question ? "q1" : "p1", resolution)
        if l.from == .longPermission, var body = prompt["body"] as? [String: Any] { body["detail"] = Self.longCommand; prompt["body"] = body }
        prompt["itemId"] = "live-\(l.from.rawValue)"
        return base + [Self.item(Self.turn2, 13, 40 * m, turn: nil, ["kind": "turn", "turnId": "demo-run-2", "state": "running", "startedAt": l.at]), prompt]
    }

    /// A script too long for a notification (AndroidCenter.maxPayload).
    static let longCommand: String = {
        let files = (1...60).map { "Sources/Promo/Banner\($0)/View.swift" }.joined(separator: " ")
        return "{\n  \"command\": \"swift format --in-place \(files) && swift test && git commit --all --message 'Format the banners' && git push\"\n}"
    }()

    static func narration(_ id: String, _ index: Int, _ text: String) -> [String: Any] {
        item(id, 13, 41 * 60_000, turn: turn2, ["kind": "message", "role": "reasoning", "state": "completed",
                                                "blocks": [["type": "text", "text": text, "presentation": "narration"]]]).merging(["sequenceIndex": index]) { $1 }
    }
    /// What a bot sent: an image and a document the chat kept, and a file it has only the name of.
    static let sentFiles: String = {
        let files = [["name": "Crash screenshot.png", "path": DemoFiles.attachedImage], ["name": "Profile plan 2026-12-14.md", "path": DemoFiles.attachedPlan], ["name": "trace.log"]]
        return (try? JSONSerialization.data(withJSONObject: files)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }()

    /// The static demo's permission (`p1`) or question (`q1`).
    static func prompt(_ id: String, _ resolution: [String: Any] = ["state": "pending", "selectedOptionId": NSNull()]) -> [String: Any] {
        id == "p1" ? item("p1", 15, 42 * 60_000, turn: turn2, [
                "kind": "approval", "title": "Allow Bash?", "toolName": "Bash", "description": "Open the pull request", "declineFeedback": true,
                "detail": "{\n  \"command\": \"gh pr create --fill --base main\"\n}",
                "options": [["id": "allow", "label": "Allow", "intent": "allow_once"], ["id": "allowForSession", "label": "Allow for this session", "intent": "allow_always"],
                            ["id": "deny", "label": "Deny", "intent": "reject_once"]],
                "resolution": resolution])
            : item("q1", 16, 42 * 60_000, turn: turn2, [
                "kind": "question", "question": "Which branch should the pull request target?",
                "questions": [["id": "q1", "question": "Which branch should the pull request target?", "header": "Base", "multiSelect": false, "freeTextQuestionId": "q1",
                               "options": [["id": "q1:main", "label": "main", "description": "The default branch"],
                                           ["id": "q1:release", "label": "release/0.11", "description": "The release in progress"]]]],
                "resolution": resolution])
    }

    func items(_ sessionId: String) -> [[String: Any]] {
        let m: Int64 = 60_000
        let base: [[String: Any]] = [
            Self.item("u1", 1, 0, turn: nil, Self.text("user", "The settings page crashes when the profile list is empty. Can you fix it and add a test? Screenshot and plan: @\"\(DemoFiles.attachedImage)\" @\"\(DemoFiles.attachedPlan)\" @\(DemoFiles.attachedGone) @\"\(DemoFiles.attachedLong)\"")),
            Self.item(Self.turn1, 2, 0, turn: nil, ["kind": "turn", "state": "completed", "startedAt": Self.t0 + 1000, "completedAt": Self.t0 + 1000 + 31 * m + 1000]),
            Self.item("r1", 3, 2000, turn: Self.turn1, ["kind": "message", "role": "reasoning", "state": "completed",
                                                        "blocks": [["type": "text", "text": "Looking for where the list reads its first profile."]]]),
            Self.item("t1", 4, 3 * m, turn: Self.turn1, Self.tool("Bash", ["command": "rg -n 'profiles\\[0\\]' Sources", "description": "Find where the list reads its first profile"],
                                                                "Sources/Settings/ProfileList.swift:42:        let first = profiles[0]")),
            Self.item("t2", 5, 5 * m, turn: Self.turn1, Self.tool("Read", ["file_path": "Sources/Settings/ProfileList.swift"], "40  var body: some View {\n41      List {\n42          let first = profiles[0]")),
            Self.item("t3", 6, 9 * m, turn: Self.turn1, Self.tool("Edit", ["file_path": "Sources/Settings/ProfileList.swift",
                                                                          "old_string": "        let first = profiles[0]",
                                                                          "new_string": "        guard let first = profiles.first else { return .empty }\n        selection = selection ?? first.id\n        // An empty list shows the empty state.\n        let rows = profiles"], "The file was updated.")),
            Self.item("t4", 7, 14 * m, turn: Self.turn1, Self.tool("Write", ["file_path": "Tests/SettingsTests/ProfileListTests.swift",
                                                                           "content": (1...38).map { "// test line \($0)" }.joined(separator: "\n") + "\n"], "File created.")),
            Self.item("t4c", 7, 20 * m, turn: Self.turn1, ["kind": "status", "text": "Context compacted", "presentation": "compaction",
                                                           "compaction": ["tokensBefore": 182_400, "tokensAfter": 40_100]]).merging(["sequenceIndex": 1]) { $1 },
            Self.item("t4f", 7, 24 * m, turn: Self.turn1, Self.tool("Bash", ["command": "swift test --filter ProfileListTests", "description": "Run the new tests"],
                                                                 "Building for debugging...\nerror: cannot find 'EmptyState' in scope\nerror: fatal error encountered while building", state: "failed"))
                .merging(["sequenceIndex": 2]) { $1 },
            Self.item("t5", 8, 29 * m, turn: Self.turn1, Self.tool("Bash", ["command": "swift test --filter ProfileListTests", "description": "Run the new tests again"], "✔ Test emptyListShowsEmptyState() passed\n✔ Test oneProfileIsSelected() passed\n✔ Test removedSelectionFallsBack() passed\n✔ 3 tests passed")),
            Self.item("t5b", 8, 30 * m, turn: Self.turn1, Self.tool("Read", ["file_path": Self.screenshot], "")).merging(["sequenceIndex": 1]) { $1 },
            Self.item("t5c", 8, 30 * m, turn: Self.turn1, Self.tool("Read", ["file_path": Self.screenshotFixed], "")).merging(["sequenceIndex": 2]) { $1 },
            Self.item("a1", 9, 31 * m, turn: Self.turn1, Self.text("assistant", Self.reply)),
            Self.item("m1", 10, 34 * m, turn: nil, Self.mail(from: ["address": "orca_session_id:demo-worker", "name": "Profile tests", "agent": "codex", "relation": "worker"],
                                                          type: "worker_done", subject: "Tests: empty and removed profiles covered",
                                                          body: "Added three cases to `ProfileListTests`:\n\n- an empty list shows the empty state\n- one profile is selected\n- a removed selection falls back to the first\n\nAll pass on macOS and Linux.")),
            Self.item("m2", 11, 36 * m, turn: nil, Self.mail(from: ["address": "orca_session_id:b-rel-home", "name": "Release Watcher", "bot": true, "botAvatar": "mascot:A1"], type: "status", subject: "CI: build and tests green on fix/empty-profiles",
                                                          body: "macOS 2 min 10 s, Linux 3 min 4 s.")),
            Self.item("u2", 12, 40 * m, turn: nil, Self.text("user", "Yes, open a pull request with a short description.")),
        ]
        if let live = liveItems(sessionId, base) { return live }
        if sessionId == Self.finished { return base.dropLast() + lock.withLock { sent } }
        if sessionId == Self.limited, let n = lock.withLock({ rewoundAt }) { return base.dropLast() + lock.withLock { sent.dropFirst(n) } }
        if sessionId == Self.limited {
            return base + [
                Self.item(Self.turn2, 13, 40 * m, turn: nil, ["kind": "turn", "state": "completed", "outcome": "failure", "startedAt": Self.t0 + 40 * m, "completedAt": Self.t0 + 43 * m]),
                Self.item("t6", 14, 41 * m, turn: Self.turn2, Self.tool("Bash", ["command": "git push -u origin fix/empty-profiles", "description": "Push the branch"],
                                                                    "branch 'fix/empty-profiles' set up to track 'origin/fix/empty-profiles'.")),
                Self.item("l1", 15, 43 * m, turn: Self.turn2, ["kind": "status", "text": "Claude hit its session limit.", "tone": "warning",
                                                              "failure": ["kind": "usageLimitReached", "usageLimit": ["window": "session", "resetsAt": Self.limitReset]]]),
            ] + lock.withLock { sent }
        }
        if sessionId == Self.planning {
            return base + [
                Self.item(Self.turn2, 13, 40 * m, turn: nil, ["kind": "turn", "turnId": "demo-run-2", "state": "running", "startedAt": Self.t0 + 40 * m]),
                // Claude's words between its steps (Orca's narration), then files a bot sent to its chat app.
                Self.narration("n1", 1, "The branch is ready. Reading how this repository describes its pull requests."),
                Self.item("t6", 13, 41 * m, turn: Self.turn2, Self.tool("Bash", ["command": "gh pr list --state merged --limit 5", "description": "List the last pull requests"], "#70 Banner spacing")).merging(["sequenceIndex": 2]) { $1 },
                Self.narration("n2", 3, "They are short: one line on the problem, one on the change. I'll write it the same way."),
                Self.item("sf1", 13, 41 * m, turn: Self.turn2, ["kind": "status", "presentation": "turn-notice", "text": "The crash and the plan, for the channel.\n\nSent Crash screenshot.png, Profile plan 2026-12-14.md, trace.log",
                          "providerFrame": ["provider": "orca", "kind": "bot-sent-files.v1", "payload": ["head": Self.sentFiles]]]).merging(["sequenceIndex": 4]) { $1 },
                // No `declineFeedback`, as Codex's: words typed with the decline go as a message into the turn.
                Self.item("p2", 14, 42 * m, turn: Self.turn2, [
                    "kind": "approval", "title": "Ready to code?", "toolName": "ExitPlanMode", "detail": NSNull(),
                    "subject": ["kind": "plan", "filePath": "~/.claude/plans/pull-request.md",
                                "text": "## Open the pull request\n\n1. Push `fix/empty-profiles`\n2. Write a short description: the crash, the guard, the three tests\n3. Ask for a review from the settings owners\n\nNo other files change."],
                    "options": [["id": "acceptEdits", "label": "Yes, and accept edits", "intent": "allow_always"], ["id": "default", "label": "Yes, and ask before edits", "intent": "allow_once"],
                                ["id": "keepPlanning", "label": "No, keep planning", "intent": "reject_once"]],
                    "resolution": ["state": "pending", "selectedOptionId": NSNull()]]),
            ] + lock.withLock { sent }
        }
        if sessionId == Self.batching {
            return base + [
                // The model changed from the command line before the last message (Orca's switch divider).
                Self.item("sw1", 11, 38 * m, turn: nil, ["kind": "status", "presentation": "model-switched", "text": "Switched from Opus 5.5 to Sonnet 5.5",
                                                         "harnessSwitch": ["fromAgent": "claude", "toAgent": "claude", "fromModel": "claude-opus-5-5", "toModel": "claude-sonnet-5-5",
                                                                           "fromModelLabel": "Opus 5.5", "changedBy": ["at": Self.t0 + 38 * m, "via": "cli"]]])
                    .merging(["sequenceIndex": 1]) { $1 },
                Self.item(Self.turn2, 13, 40 * m, turn: nil, ["kind": "turn", "turnId": "demo-run-2", "state": "running", "startedAt": Self.t0 + 40 * m]),
                // Coloured output, as a terminal writes it: the chat shows it without the escape codes.
                Self.item("t6", 14, 41 * m, turn: Self.turn2, Self.tool("Bash", ["command": "git push -u origin fix/empty-profiles"], "\u{1B}[32mbranch 'fix/empty-profiles' set up to track 'origin/fix/empty-profiles'.\u{1B}[0m")),
                // The agent's plan as ACP agents write it (Orca's Plan card, a checklist with its running step).
                Self.item("pl1", 14, 41 * m, turn: Self.turn2, ["kind": "status", "presentation": "plan-document",
                                                              "text": "- [x] Push `fix/empty-profiles`\n- [~] Write the pull request's description\n- [ ] Ask the settings owners for a review"])
                    .merging(["sequenceIndex": 1]) { $1 },
            ] + lock.withLock { sent + (batched.map { [$0] } ?? []) }
        }
        return base + [
            Self.item(Self.turn2, 13, 40 * m, turn: nil, ["kind": "turn", "turnId": "demo-run-2", "state": "running", "startedAt": Self.t0 + 40 * m]),
            Self.item("t6", 14, 41 * m, turn: Self.turn2, Self.tool("Bash", ["command": "git push -u origin fix/empty-profiles"], "branch 'fix/empty-profiles' set up to track 'origin/fix/empty-profiles'.")),
            Self.prompt("p1"), Self.prompt("q1"),
        ] + (sessionId == Self.compacting ? [Self.signIn] : []) + lock.withLock { sent }
    }

    /// An MCP server's sign-in, as Orca writes an agent's URL request: a page to open, Open or Decline.
    static let signIn = item("si1", 17, 43 * 60_000, turn: turn2, [
        "kind": "approval", "title": "Sign-in requested", "description": "Sign in to Linear so the agent can read the issue.", "personOnly": true, "detail": NSNull(),
        "subject": ["kind": "url", "url": "https://linear.app/oauth/authorize?client_id=demo&scope=read"],
        "options": [["id": "open", "label": "Open sign-in page"], ["id": "decline", "label": "Decline"]],
        "resolution": ["state": "pending", "selectedOptionId": NSNull()]])

    func page(_ sessionId: String) -> [String: Any] {
        let limited = sessionId == Self.limited
        var queued: [[String: Any]] = lock.withLock { steered } || limited || [Self.planning, Self.finished].contains(sessionId) ? [] : [["messageId": "qm1", "body": Self.text("user", Self.queuedText)]]
        if sessionId == Self.batching {
            queued = lock.withLock { batched } != nil ? [] : [["messageId": "qb1", "batchRevision": "demo-queue-1", "body": Self.text("user", Self.queuedText)],
                                                       ["messageId": "qb2", "body": Self.text("user", Self.batchText)]]
        }
        let live = lock.withLock { self.live[sessionId] }
        if live != nil { queued = [] }
        var p: [String: Any] = ["items": items(sessionId), "fence": 1, "hasOlder": false, "working": live.map { $0.phase != .message } ?? !(limited || sessionId == Self.finished), "queuedMessages": queued,
                                "epoch": limited && lock.withLock({ rewoundAt }) != nil ? "demo-2" : "demo-1"]
        if sessionId == Self.coordinator {
            p["backgroundTasks"] = ["state": "monitoring", "workerDock": ["revision": "1", "open": true],
                                    "tasks": [["id": "demo-task-1", "kind": "agent", "description": "Find every caller of the old checkout API",
                                               "state": "working", "startedAt": Self.now() - 3 * 60_000],
                                              ["id": "demo-task-2", "kind": "command", "description": "npm run dev", "state": "working",
                                               "startedAt": Self.now() - 12 * 60_000],
                                              ["id": "demo-task-3", "kind": "monitor", "description": "Watch the checkout logs for 500s",
                                               "state": "monitoring", "startedAt": Self.now() - 9 * 60_000]],
                                    "settledTasks": [["id": "demo-task-0", "kind": "command", "description": "npm test", "state": "done"]]]
        }
        if let w = childWork(sessionId) { p["backgroundTasks"] = w }
        return p
    }

    /// The two chats' workflows and finished subagents, as Orca's child-work views (`children`, `finishedRuns`).
    func childWork(_ sessionId: String) -> [String: Any]? {
        guard [Self.workflow, Self.finished].contains(sessionId) else { return nil }
        let now = Self.now(), m: Int64 = 60_000
        func view(_ id: String, _ kind: String, _ what: String, from: Int64, to: Int64? = nil, _ more: [String: Any] = [:]) -> [String: Any] {
            var v: [String: Any] = ["id": "child-\(id)", "providerId": id, "kind": kind, "description": what, "state": to == nil ? "working" : "done",
                                    "membership": to == nil ? "live" : "settled", "firstObservedAt": now - from * m, "observedAt": now, "stoppable": to == nil,
                                    "invocation": ["invocationId": id, "generation": 1]]
            if let to { v["settledAt"] = now - to * m; v["outcome"] = "succeeded" }
            return v.merging(more) { $1 }
        }
        func phase(_ i: Int, _ title: String, _ total: Int, done: Int, failed: Int = 0, queued: Int = 0) -> [String: Any] {
            ["index": i, "title": title, "total": total, "done": done, "failed": failed, "queued": queued]
        }
        func agent(_ i: Int, _ phase: Int, _ label: String, _ state: String, _ more: [String: Any] = [:]) -> [String: Any] {
            ["index": i, "label": label, "phaseIndex": phase, "state": state].merging(state == "queued" ? [:] : ["model": "claude-sonnet-5-5"]) { $1 }.merging(more) { $1 }
        }
        if sessionId == Self.workflow {
            let run = view("demo-run", "workflow", "Review the checkout copy", from: 6, ["workflow": [
                "phases": [phase(1, "Read the pages", 3, done: 3), phase(2, "Review", 6, done: 3, failed: 1, queued: 1), phase(3, "Write the report", 0, done: 0)],
                "agents": [agent(1, 1, "Cart page", "done", ["tokens": 18_600, "durationMs": 48_000]), agent(2, 1, "Payment page", "done", ["tokens": 22_100, "durationMs": 61_000]),
                           agent(3, 1, "Receipt page", "done", ["tokens": 9_400, "durationMs": 35_000]),
                           agent(4, 2, "Tone of voice", "done", ["tokens": 31_200, "durationMs": 95_000]), agent(5, 2, "Button labels", "done", ["tokens": 12_800, "durationMs": 52_000]),
                           agent(6, 2, "Error messages", "running", ["tokens": 27_300, "startedAt": now - 2 * m, "toolName": "Read", "activity": "src/checkout/errors.ts"]),
                           agent(7, 2, "Prices and currencies", "failed", ["tokens": 4_200, "durationMs": 12_000, "error": "API Error: 529 Overloaded. The model did not answer after 10 tries."]),
                           agent(8, 2, "Screen reader labels", "queued"), agent(9, 2, "Legal lines", "done", ["tokens": 8_100, "durationMs": 41_000])]]])
            return ["state": "monitoring", "tasks": [["id": "demo-run", "kind": "workflow", "description": "Review the checkout copy", "state": "working", "startedAt": now - 6 * m]],
                    "children": [run], "finishedRuns": [view("demo-sub", "agent", "Find where the copy lives", from: 11, to: 8, ["lastMessage": "All of it is in `src/checkout/copy.ts`."])]]
        }
        let wrote = lock.withLock { wroteAt }
        let run = view("demo-audit", "workflow", "Check the banner on every page", from: 40, to: 31, ["workflow": [
            "phases": [phase(1, "Screenshots", 4, done: 3, failed: 1), phase(2, "Compare", 2, done: 2)],
            "agents": [agent(1, 1, "Home", "done", ["durationMs": 44_000]), agent(2, 1, "Search", "done", ["durationMs": 39_000]), agent(3, 1, "Cart", "done", ["durationMs": 51_000]),
                       agent(4, 1, "Receipt", "failed", ["durationMs": 90_000, "error": "The page did not load in 90 seconds."]),
                       agent(5, 2, "Phone widths", "done", ["durationMs": 72_000]), agent(6, 2, "Desktop widths", "done", ["durationMs": 66_000])]]])
        // The host lets the finished subagents go with the person's next message; the workflow stays.
        let agents = wrote != nil ? [] : [view("demo-a", "agent", "Compress the banner images", from: 30, to: 27, ["lastMessage": "Four images, 312 KB less."]),
                                          view("demo-b", "agent", "Look for other banners", from: 30, to: 25, ["lastMessage": "None besides the one on the home page."])]
        var out: [String: Any] = ["state": "monitoring", "tasks": [Any](), "children": [Any](), "finishedRuns": [run] + agents]
        out["lastSendAt"] = wrote ?? now - 50 * m
        return out
    }

    /// The demo chat that coordinates workers: "Checkout redesign", whose children are on both machines.
    static let coordinator = "c-main-new"
    static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    /// "Checkout redesign" dispatched two workers that run (one on the build server, waiting for its person) and one
    /// that finished a few minutes ago; every other demo chat dispatched none.
    public func chatWorkers(_ sessionId: String, started: [ChatStart] = []) async throws -> [ChatWorker] {
        guard sessionId == Self.coordinator else { return [] }
        let now = Self.now(), m: Int64 = 60_000
        let rows: [[String: Any]] = [
            ["dispatchId": "ctx_demo_cart", "title": "Cart totals", "agent": "claude", "state": "working", "activity": "working", "host": "local",
             "worktreeId": "repo-shop::/home/dev/code/web-shop-cart", "chatSessionId": "c-cart", "startedAt": now - 20 * m],
            ["dispatchId": "ctx_demo_pay", "title": "Payment step", "agent": "claude", "state": "working", "activity": "blocked", "host": "remote",
             "hostEnvironmentId": "env-1", "worktreeId": "repo-b-shop::/srv/work/payment-step", "chatSessionId": "c-pay", "startedAt": now - 48 * m],
            ["dispatchId": "ctx_demo_copy", "title": "Copy for the empty cart", "agent": "codex", "state": "completed", "host": "local",
             "startedAt": now - 30 * m, "settledAt": now - 6 * m],
        ]
        return rows.map { ChatWorker(LinkJSON($0)) }
    }

    public func supports(_ capability: String) -> Bool { true }

    public func chatStream(_ sessionId: String) -> ChatStream {
        let id = UUID()
        let frames = AsyncThrowingStream<ChatFrame, Error> { cont in
            cont.yield(.page(ChatPage(LinkJSON(page(sessionId)))))
            lock.withLock { sinks[id] = cont; sinkChats[id] = sessionId }
        }
        let compacting = sessionId == Self.compacting
        // The chat that queues while it works waits on its provider: a dropped connection, the second try of ten.
        let retry = sessionId == Self.batching ? ChatRetry(kind: "connection_error", attempt: 2, maxAttempts: 10) : nil
        let events = AsyncThrowingStream<ChatEvent, Error> { cont in
            let t = Task {
                do {
                    for try await f in frames { cont.yield(ChatEvent(f, compacting: compacting ? true : retry != nil ? false : nil, retry: retry)) }
                    cont.finish()
                } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in t.cancel() }
        }
        return ChatStream(events: events, suggestions: false, stop: { [weak self] in
            guard let self else { return }
            self.lock.withLock { self.sinkChats.removeValue(forKey: id); return self.sinks.removeValue(forKey: id) }?.finish()
        })
    }

    /// The limited chat's automatic continue, as the host's status stream says it.
    func limitNews() -> [ChatLimitChange] {
        let on = lock.withLock { autoContinue }
        let summary: [String: Any] = ["sessionId": Self.limited, "usageLimitContinue": ["turnItemId": Self.turn2, "resetsAt": Self.limitReset,
                                                                                       "state": on ? "scheduled" : "cancelled"]]
        return [ChatLimitChange(Self.limited, ChatLimit(summary: LinkJSON(summary)))]
    }

    public func chatLimitFeed() -> AsyncThrowingStream<[ChatLimitChange], Error> {
        let id = UUID()
        return AsyncThrowingStream { cont in
            cont.yield(limitNews())
            lock.withLock { feeds[id] = cont }
            cont.onTermination = { [weak self] _ in _ = self?.lock.withLock { self?.feeds.removeValue(forKey: id) } }
        }
    }

    public func chatLimitContinue(_ sessionId: String, turnItemId: String, resetsAt: Double, on: Bool) async throws {
        guard sessionId == Self.limited, turnItemId == Self.turn2, resetsAt == Self.limitReset else { throw RPCError(code: "not_found", message: "No such limit.") }
        let conts = lock.withLock { autoContinue = on; return Array(feeds.values) }
        let news = limitNews()
        for c in conts { c.yield(news) }
    }

    public func chatHistory(_ sessionId: String, before cursor: ChatCursor, limit: Int) async throws -> ChatPage { ChatPage(LinkJSON(["items": [Any]()])) }
    public func chatTail(_ sessionId: String, limit: Int) async throws -> ChatPage { ChatPage(LinkJSON(page(sessionId))) }

    public func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?, operationId: String?) async throws -> ChatWrite {
        if let w = answerLive(sessionId, text) { return w }
        let item = lock.withLock { () -> [String: Any] in
            let it = Self.item("s\(sent.count)", 100 + sent.count, 50 * 60_000 + Int64(sent.count) * 1000, turn: nil, Self.text("user", text))
            sent.append(it)
            if sessionId == Self.finished { wroteAt = Self.now() }
            return it
        }
        let roster = sessionId == Self.finished ? childWork(sessionId).flatMap { ChatTasks(frame: LinkJSON(["backgroundTasks": $0])) } : nil
        let conts = lock.withLock { sinks.map { ($1, sinkChats[$0] == Self.finished ? roster : nil) } }
        for (c, tasks) in conts { c.yield(.batch(items: [ChatItem(LinkJSON(item))], removed: [], fence: 1, queued: nil, working: true, tasks: tasks)) }
        return .accepted(LinkJSON([:]))
    }

    /// As Orca's host does it: a new epoch, and every stream of the chat starts over from its page.
    public func chatRewind(_ sessionId: String, fence: Int64?, itemId: String, epoch: String, restoreFiles: Bool?) async throws -> ChatRewind {
        guard sessionId == Self.limited else { return ChatRewind(refused: "busy") }
        guard itemId == "u2" else { return ChatRewind(refused: "history-limit") }
        let conts = lock.withLock { rewoundAt = sent.count; return sinks.filter { sinkChats[$0.key] == sessionId }.map(\.value) }
        let fresh = ChatPage(LinkJSON(page(sessionId)))
        for c in conts { c.yield(.page(fresh)) }
        return ChatRewind(filesRestored: restoreFiles == true ? true : nil)
    }
    public func chatRewindCheckpoint(_ sessionId: String, itemId: String) async throws -> String? { itemId == "u2" ? nil : "no-checkpoint" }

    public func chatCancel(_ sessionId: String, fence: Int64?) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    public func chatDeleteQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite { .accepted(LinkJSON([:])) }
    /// As Orca's host steers it: the queued message leaves the queue and joins the running turn as the person's message.
    public func chatSendQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite {
        let (item, conts) = lock.withLock { () -> ([String: Any], [AsyncThrowingStream<ChatFrame, Error>.Continuation]) in
            let it = Self.item("orca:steer-\(messageId)", 100 + sent.count, 50 * 60_000 + Int64(sent.count) * 1000, turn: Self.turn2, Self.text("user", Self.queuedText))
            sent.append(it)
            steered = true
            return (it, Array(sinks.values))
        }
        for c in conts { c.yield(.batch(items: [ChatItem(LinkJSON(item))], removed: [], fence: 1, queued: [], working: true)) }
        return .accepted(LinkJSON([:]))
    }
    /// As Orca's host joins a batch to the running turn: the queue empties and its messages come as one of the person's.
    public func chatSendAllQueued(_ sessionId: String, fence: Int64?, revision: String, messageIds: [String], liveTurnId: String?) async throws -> ChatWrite {
        guard sessionId == Self.batching, revision == "demo-queue-1", messageIds == ["qb1", "qb2"] else {
            return .refused(code: "agent_session_operation_invalid", message: "The queue changed. Check the latest messages and try again.")
        }
        let (item, conts) = lock.withLock { () -> ([String: Any], [AsyncThrowingStream<ChatFrame, Error>.Continuation]) in
            let it = Self.item("orca:batch-demo", 99, 50 * 60_000, turn: Self.turn2, Self.text("user", Self.queuedText + "\n\n" + Self.batchText))
            batched = it
            return (it, sinks.filter { sinkChats[$0.key] == sessionId }.map(\.value))
        }
        for c in conts { c.yield(.batch(items: [ChatItem(LinkJSON(item))], removed: [], fence: 1, queued: [], working: true)) }
        return .accepted(LinkJSON(["clientMessageId": "orca:batch-demo"]))
    }
    public func chatApprove(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, optionId: String, feedback: String?) async throws -> ChatWrite {
        answerLive(sessionId, optionId) ?? .accepted(LinkJSON([:]))
    }
    public func chatAnswer(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, answers: [ChatAnswer]) async throws -> ChatWrite {
        answerLive(sessionId, answers.first?.other ?? answers.first?.optionIds.first ?? "") ?? .accepted(LinkJSON([:]))
    }
    public func chatSetOption(_ sessionId: String, fence: Int64?, key: String, value: String) async throws -> ChatWrite { .accepted(LinkJSON([:])) }

    public func chatItem(_ sessionId: String, itemId: String) async throws -> ChatItem {
        guard let it = items(sessionId).first(where: { $0["itemId"] as? String == itemId }) else { throw RPCError(code: "not_found", message: "No such item.") }
        return ChatItem(LinkJSON(it))
    }

    public func chatCommands(_ sessionId: String) async throws -> [ChatCommand] {
        [["name": "compact", "kind": "command", "description": "Summarize the conversation to free context"],
         ["name": "review", "kind": "command", "description": "Review the current changes", "argumentHint": "[pr]"],
         ["name": "release-notes", "kind": "skill", "displayName": "Release notes", "description": "Write release notes from merged pull requests"]].map { ChatCommand(LinkJSON($0)) }
    }

    public func chatOptions(_ sessionId: String) async throws -> ChatOptions {
        // Strongest first, as some agents list them; Haiku has no levels (no effort control).
        let levels: [[String: Any]] = ["max", "xhigh", "high", "medium", "low"].map { ["value": $0, "label": $0 == "xhigh" ? "Extra high" : $0.capitalized] }
        return ChatOptions(LinkJSON(["current": ["model": "claude-opus-5-5", "effort": "high", "permissionMode": "ask", "interactionMode": "default"],
                                     "models": [["id": "claude-opus-5-5", "label": "Opus 5.5", "efforts": levels,
                                                 "chatEfforts": [["value": "ultracode", "label": "Ultracode"]], "ultracodeAtAnyLevel": true],
                                                ["id": "claude-sonnet-5-5", "label": "Sonnet 5.5", "efforts": levels],
                                                ["id": "claude-haiku-5-5", "label": "Haiku 5.5", "efforts": []],
                                                ["id": "claude-opus-5", "label": "Opus 5", "efforts": levels], ["id": "opus", "label": "Opus", "resolvedModel": "claude-opus-5-5"]].map {
                                         ["resolvedModel": $0["id"]!].merging($0) { $1 } },
                                     "accountUsage": true, "steering": "inject", "rewind": ["supported": true]]), permissionModes: true)
    }

    /// In the price check's workspace, the demo's Claude Code is behind the release its newest model needs, until it is updated.
    public func chatCli(worktree: String, agent: String) async throws -> ChatCli {
        let old = worktree.hasSuffix("/price-check") && !lock.withLock { cliUpdated }
        return ChatCli(LinkJSON(old ? ["updates": [["agent": agent, "installedVersion": "2.1.280", "latestVersion": "2.1.290", "command": "claude update", "runnable": true,
                                                  "models": [["id": "claude-fable-5-2", "name": "Fable 5.2", "minVersion": "2.1.290"]]]]]
                                    : ["updates": [Any](), "installed": [agent: "2.1.290"]]), agent: agent)
    }
    public func chatCliUpdate(agent: String) async throws -> String? {
        try await Task.sleep(nanoseconds: 1_000_000_000)
        lock.withLock { cliUpdated = true }
        return nil
    }

    public func chatAccountUsage(_ sessionId: String) async -> ChatUsage {
        let now = Double(Self.now()), h = 3_600_000.0
        func window(_ minutes: Int, _ used: Double, _ resetsIn: Double) -> [String: Any] { ["usedPercent": used, "windowMinutes": minutes, "resetsAt": now + resetsIn] }
        return ChatUsage(LinkJSON(["status": "ok", "account": ["kind": "managed", "email": "me@example.com", "displayName": "Work"],
                                   "rateLimits": ["provider": "claude", "status": "ok", "error": NSNull(), "session": window(300, 42, 2.25 * h),
                                                  "weekly": window(10080, 67, 77 * h), "fableWeekly": window(10080, 18, 77 * h)]]))
    }

    public func chatUpload(_ sessionId: String, name: String, bytes: Data) async throws -> String {
        let path = "/home/me/.config/orca/agent-session-attachments/\(UUID().uuidString.lowercased())/\(name)"
        lock.withLock { uploads[path] = bytes }
        return path
    }
    /// Two pages, for the phone check: a visual whose script keeps something in the browser's storage, and one that shows an
    /// image named in its place, as Orca's host answers.
    public func chatVisual(_ sessionId: String, file: String) async throws -> String? {
        if file == "shot.png" { return #"<img src="shot.png" style="display:block;max-width:100%">"# }
        return file == "storage.html" ? "<p>hi</p><script>localStorage.setItem('n', 1); localStorage.m = 2; sessionStorage.clear(); parent.postMessage({ stored: localStorage.getItem('n') + localStorage.m + localStorage.length + localStorage.getItem('x') }, '*')</script>" : nil
    }
    public func chatVisualImage(_ sessionId: String, src: String, maxBytes: Int) async throws -> (data: Data, mime: String)? {
        src == "shot.png" ? DemoFiles.all["docs/screenshots/profiles-empty.png"].map { ($0.data, "image/png") } : nil
    }
    public func chatAttachment(path: String) async throws -> (data: Data, mime: String)? {
        guard let d = lock.withLock({ uploads[path] }) ?? DemoFiles.all[path]?.data, let m = ChatFilePolicy.images[(path as NSString).pathExtension.lowercased()] else { return nil }
        return (d, m)
    }
    public func chatHostImage(worktree: String, path: String) async throws -> (data: Data, mime: String)? {
        path == Self.screenshot ? DemoFiles.all["docs/screenshots/profiles-empty.png"].map { ($0.data, "image/png") }
            : path == Self.screenshotFixed ? (Self.screenshotFixedPNG, "image/png") : nil
    }
    public func chatCreate(worktree: String, agent: String) async throws -> String { UUID().uuidString.lowercased() }
    public func chatAgents() async throws -> [String] { ["claude"] }

    // `@`: the demo board's two bots, one on each machine (their chats are the board's), and a few of the workspace's paths.
    public func chatMentionBots(timeout: TimeInterval) async throws -> [ChatMentionBot] {
        self === Self.build
            ? [ChatMentionBot(id: "bot-release", name: "Release Watcher", purpose: "Follows releases and drafts their notes", avatar: "mascot:A1", avatarColor: "#1f2126")]
            : [ChatMentionBot(id: "bot-researcher", name: "Researcher", purpose: "Looks things up and writes short, sourced summaries", avatar: "mascot:K2", avatarColor: "#c9b8e8")]
    }
    public var chatPeer: ChatPeer { ChatPeer(serverKey: self === Self.build ? "demo-build" : "demo-local") }
    public func chatPairedServers(timeout: TimeInterval) async throws -> [ChatPairedServer] {
        self === Self.build ? [] : [ChatPairedServer(environmentId: "env-1", key: "demo-build", asks: true)]
    }
    public func chatMentionBotChats(botId: String, callerSessionId: String) async throws -> [ChatMentionChat] {
        let now = Self.now(), min: Int64 = 60_000
        return botId == "bot-release"
            ? [ChatMentionChat(id: "b-rel-home", title: "Home", home: true, at: now - 50 * min),
               ChatMentionChat(id: "b-rel-notes", title: "Approve the 2.4 release notes", home: false, at: now - 8 * min)]
            : [ChatMentionChat(id: "b-res-home", title: "Home", home: true, at: now - 90 * min),
               ChatMentionChat(id: "b-res-log", title: "Summarise this week's changelog", home: false, at: now - 3 * min),
               ChatMentionChat(id: "b-res-plans", title: "Compare three hosting plans", home: false, at: now - 40 * min)]
    }
    static let mentionPaths = ["src/", "src/checkout/", "src/checkout/Checkout.tsx", "src/checkout/totals.ts", "src/cart/Cart.tsx",
                               "docs/", "docs/checkout.md", "README.md", "package.json", "tests/checkout.test.ts"]
    public func chatMentionFiles(worktree: String, query: String, limit: Int) async throws -> [String] {
        let q = query.lowercased()
        return Array(Self.mentionPaths.filter { q.isEmpty || $0.lowercased().contains(q) }.prefix(limit))
    }

    public func resolveChatPath(worktree: String, sessionId: String, pathText: String) async throws -> PathResolution { DemoFiles.resolve(pathText) }
    public func fileStat(_ source: FileSource) async throws -> FileStat {
        guard let d = DemoFiles.file(source) else { throw RPCError(code: "not_found", message: "No such file.") }
        return FileStat(size: Int64(d.count))
    }
    public func fileChunk(_ source: FileSource, offset: Int64, length: Int) async throws -> FileChunk {
        guard let d = DemoFiles.file(source) else { throw RPCError(code: "not_found", message: "No such file.") }
        let a = Int(min(Int64(d.count), offset)), b = min(d.count, a + length)
        return FileChunk(data: d.subdata(in: a..<b), eof: b >= d.count)
    }
}
