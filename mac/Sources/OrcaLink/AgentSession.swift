import Foundation

// A paired device's structured chat (Orca's native chats): the `agentSession.*` methods Orca serves its phone, the
// mutation envelope they need, and the stream's frames. The models below are what a board draws; every field is read
// tolerantly from the host's JSON, as `LinkJSON` does, since chats' shapes grow between Orca releases.

/// The chat methods. Each one is used only when the host advertises its capability, or until it answers
/// `method_not_found` (visuals have no capability of their own).
public enum ChatMethod {
    public static let history = "agentSession.history"
    public static let send = "agentSession.send"
    public static let cancel = "agentSession.cancel"
    public static let queuedDelete = "agentSession.queuedMessageDelete"
    public static let queuedSend = "agentSession.queuedMessageSend"
    /// Send all: the whole queue as one message (`{batch: {revision, messageIds, liveTurnId?}}`).
    public static let queuedSendAll = "agentSession.queuedMessagesSendAll"
    public static let respondToApproval = "agentSession.respondToApproval"
    public static let respondToQuestion = "agentSession.respondToQuestion"
    public static let item = "agentSession.item"
    public static let readVisual = "agentSession.readVisual"
    public static let readVisualImage = "agentSession.readVisualImage"
    public static let commands = "agentSession.commands"
    public static let options = "agentSession.options"
    public static let setOption = "agentSession.setOption"
    public static let modelCatalog = "agentSession.modelCatalog"
    public static let create = "agentSession.create"
    public static let agents = "agentSession.agents"
    /// The chat's account and its usage windows (`/usage`).
    public static let accountUsage = "agentSession.accountUsage"
    /// Turns off, or back on, the host's automatic continue of a chat a usage limit stopped (`{sessionId, turnItemId, resetsAt}`).
    public static let cancelLimitContinue = "agentSession.cancelUsageLimitContinue"
    public static let resumeLimitContinue = "agentSession.resumeUsageLimitContinue"
    /// Back to one of the person's messages: it and everything after it are discarded (`{itemId, expectedEpoch, restoreFiles?}`).
    public static let rewind = "agentSession.rewind"
    /// Whether the files can go back to that message too (`{sessionId, itemId}` → `{canRestoreFiles, reason?}`).
    public static let rewindCheckpoint = "agentSession.rewindCheckpoint"
    /// The chat was read up to a journal position (`{sessionId, observedCursor}`): its host withdraws the alerts it sent before it.
    public static let acknowledgeAttention = "agentSession.acknowledgeAttention"
    public static let uploadStart = "agentSessionAttachment.uploadStart"
    public static let uploadAppend = "agentSessionAttachment.uploadAppend"
    public static let uploadCommit = "agentSessionAttachment.uploadCommit"
    public static let uploadAbort = "agentSessionAttachment.uploadAbort"
    public static let attachmentRead = "agentSessionAttachment.read"
    /// A part of a stored file, for one too large for a single reply (any file, despite the name).
    public static let attachmentPart = "agentSessionAttachment.readTextChunk"
    /// An image a chat names on its host (a screenshot an agent read), under Orca's chat-image rule. No capability:
    /// an older host answers `method_not_found` and the image isn't shown.
    public static let readChatImage = "files.readChatImage"
    /// `@` in a chat: what each bot is for (`{withoutChats: true}` → `{bots: [{id, specialty}]}`), one bot's chats
    /// (`{botId, callerSessionId}`), and the workspace's files and folders (`{worktree, query, limit}`; no capability, an
    /// older host answers `method_not_found`).
    public static let botsRoster = "bots.roster"
    /// The servers a host is paired to, each by its key's fingerprint (no capability: older hosts lack the method).
    public static let pairedServers = "pairedServerAsks.servers"
    public static let botChats = "bots.chats"
    public static let searchPaths = "files.searchPaths"
    /// A model or effort the phone picked in a chat, told to the host as Orca's phone does: a bot's Home Chat keeps it on the bot,
    /// and a Codex pick becomes the next new Codex chat's choice. No capability: an older host refuses it, and nothing changes.
    public static let rememberPicks = "settings.mutateNativeChatSessionOptions"
    /// The person's own Claude Code or Codex on the computer: whether a newer release brings models it is too old for, and
    /// installing it (`{agent}`; answers when the update ended).
    public static let cliCheck = "agentCliUpdate.check"
    public static let cliUpdate = "agentCliUpdate.run"
    public static let worktreeShow = "worktree.show"
    /// The computer's Orca settings a paired device may read.
    public static let settings = "settings.get"
}

/// What the host advertises for each chat feature.
public enum ChatCapability {
    public static let structured = "agent-session.structured.v1"
    /// `delivery: queue-if-active` on send, and the queued-message methods.
    public static let queued = "agent-session.queued-messages.v2"
    /// `writtenBehindTurn` on send: written while a turn ran, so a turn that fails first leaves it behind the messages already waiting.
    public static let behindTurn = "agent-session.send-behind-turn.v1"
    /// `agentSession.queuedMessagesSendAll`, and the queue's `batchRevision` and `batchBlock` on its first card.
    public static let queueBatch = "agent-session.queue-batch.v1"
    /// Send all may join the running turn (`liveTurnId`); older hosts refuse it until the agent finishes.
    public static let queueBatchLive = "agent-session.queue-batch-live.v1"
    public static let attachments = "agent-session.attachments.phone.v1"
    /// `agentSessionAttachment.readTextChunk`: a stored file in parts.
    public static let attachmentParts = "native-chat.text-attachment-read.v1"
    /// `agentSession.item`: one item whole ("Show full output").
    public static let item = "agent-session.item-detail.v1"
    public static let commands = "agent-session.commands-on-request.v1"
    public static let permissionModes = "agent-session.permission-modes.v1"
    public static let modelCatalog = "agent-session.coherent-model-catalog.v1"
    /// `questions[].answers` on respondToQuestion (else one packed option id).
    public static let questionAnswers = "agent-session.question-answers.v1"
    /// `capabilities.liveTextViewer` on subscribe: a shown viewer gets a reply's text as it grows.
    public static let liveText = "agent-session.live-text-viewer.v1"
    /// `capabilities.textAppend` on subscribe: a growing reply comes as only its new text (`ChatAppends`). Hosts of today
    /// send a shown viewer live text only when it takes appends; without them a reply comes in its saves, seconds apart.
    public static let textAppend = "agent-session.text-append.v1"
    /// `agentSession.accountUsage` from a phone (older hosts report `accountUsage` in options but refuse the call).
    public static let accountUsage = "agent-session.account-usage.phone.v1"
    /// The host continues a usage-limited chat at its reset and says so on `agentSession.subscribeStatus`
    /// (`usageLimitContinue`, `usageLimitSwitch`).
    public static let limitContinue = "agent-session.usage-limit-auto-continue.v1"
    /// A phone may turn that automatic continue off (`cancelUsageLimitContinue`), and back on (`resumeUsageLimitContinue`).
    public static let limitCancel = "agent-session.usage-limit-auto-continue.phone-cancel.v1"
    public static let limitResume = "agent-session.usage-limit-auto-continue.phone-resume.v1"
    /// `usageLimitContinuationOfTurnItemId` on send: the message continues that usage-limited turn.
    public static let limitContinuation = "agent-session.send-usage-limit-continuation.v1"
    /// `agentSession.rewind` from a phone (older hosts advertise `rewind.v1` but refuse the call from a paired device).
    public static let rewind = "agent-session.rewind.phone.v1"
    /// `restoreFiles` on it, and `agentSession.rewindCheckpoint` (older hosts refuse the field).
    public static let rewindFiles = "agent-session.rewind-files.v1"
    /// `agentSession.acknowledgeAttention` from a phone (older hosts advertise `attention-ack.v1` but refuse a paired device).
    public static let attentionAck = "agent-session.attention-ack.phone.v1"
    /// `agentCliUpdate.check` and `run` from a phone.
    public static let cliUpdate = "agent-cli-update.mobile.v1"
    /// An open Claude chat uses the updated Claude Code from its next message (older hosts need a new chat).
    public static let cliUpdateChat = "agent-cli-update.chat.v1"
    /// The host serves its bots to phones (`bots.list`, `bots.roster`) and reads `[Bot: <name>](bot:<id>)` in a message.
    public static let bots = "bots.mobile.v1"
    /// The host reads `[Bot: <name>](bot-chat:<bot>/<chat>)` (one of a bot's chats) and serves `bots.chats`.
    public static let botChatMentions = "bots.chat-mentions.v1"
}

// MARK: The mutation envelope

/// Orca's payload fingerprint: sha256 of `{method, sessionId, fields}` with keys sorted and undefined dropped,
/// serialized as JavaScript's `JSON.stringify` does (`computeAgentSessionPayloadFingerprint`). The host recomputes it
/// and refuses a call whose fingerprint differs.
public enum ChatFingerprint {
    public static func of(method: String, sessionId: String, fields: [String: Any]) -> String {
        let text = canonical(["method": method, "sessionId": sessionId, "fields": fields])
        return E2EECrypto.sha256(Array(text.utf8)).map { String(format: "%02x", Int($0)) }.joined()
    }

    /// Canonical JSON: sorted keys (UTF-16 order, as `<` on JS strings), no spaces, `NSNull` for null.
    public static func canonical(_ v: Any?) -> String {
        switch v {
        case nil, is NSNull: return "null"
        case let s as String: return quote(s)
        case let n as NSNumber:
            if JSONText.isBoolean(n) { return n.boolValue ? "true" : "false" }
            return number(n.doubleValue)
        case let b as Bool: return b ? "true" : "false"
        case let i as Int: return String(i)
        case let d as Double: return number(d)
        case let a as [Any]: return "[" + a.map { canonical($0) }.joined(separator: ",") + "]"
        case let a as [Any?]: return "[" + a.map { canonical($0) }.joined(separator: ",") + "]"
        case let o as [String: Any]:
            let keys = o.keys.sorted { Array($0.utf16).lexicographicallyPrecedes(Array($1.utf16)) }
            return "{" + keys.map { "\(quote($0)):\(canonical(o[$0]))" }.joined(separator: ",") + "}"
        default: return "null"
        }
    }

    static func number(_ d: Double) -> String {
        if d.isFinite, d == d.rounded(), abs(d) < 9_007_199_254_740_992 { return String(Int64(d)) }
        return d.isFinite ? String(d) : "null"
    }

    /// `JSON.stringify` for a string: `"`, `\` and control characters escaped, lone surrogates as `\uXXXX`.
    static func quote(_ s: String) -> String {
        var out = "\""
        let units = Array(s.utf16)
        var i = 0
        while i < units.count {
            let u = units[i]
            switch u {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0..<0x20: out += String(format: "\\u%04x", Int(u))
            case 0xD800...0xDBFF where i + 1 < units.count && (0xDC00...0xDFFF).contains(units[i + 1]):
                out += String(utf16CodeUnits: [u, units[i + 1]], count: 2)
                i += 1
            case 0xD800...0xDFFF: out += String(format: "\\u%04x", Int(u))
            default: out += String(utf16CodeUnits: [u], count: 1)
            }
            i += 1
        }
        return out + "\""
    }

    /// An operation id the way Orca's clients make one: `<13-digit ms>-<32 hex>`.
    public static func operationId(now: Date = Date()) -> String {
        let ms = String(Int64(now.timeIntervalSince1970 * 1000))
        return "\(ms)-\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())"
    }
}

/// A write's outcome: accepted (with its value), refused by the host (its reason), or unknown (the reply was lost).
public enum ChatWrite: @unchecked Sendable {
    case accepted(LinkJSON)
    case refused(code: String, message: String)

    /// `{ok: true, value}` or `{ok: false, refusal: {code, message}}`.
    public init(_ r: LinkJSON) {
        if r["ok"].isTrue { self = .accepted(r["value"]) } else {
            let ref = r["refusal"]
            self = .refused(code: ref["code"].optString ?? "refused", message: ref["message"].optString ?? "The computer refused it.")
        }
    }
}

/// What `agentSession.rewind` answered: done (`refused` nil), or which check refused it.
public struct ChatRewind: Codable, Equatable, Sendable {
    /// Orca's reason (`busy`, `stale-epoch`, `invalid-target`, `workspace-busy`, …; `outcome-unknown` when nothing proves
    /// it didn't run), or `refused` when the host gave none.
    public var refused: String?
    /// The files that were asked back: whether they came, and whether undoing a failed restore left some changed.
    public var filesRestored: Bool?
    public var filesRollbackIncomplete: Bool?
    /// A restore that stopped midway: the folder it left partly restored, and where the backup of its files is.
    public var filesPartlyRestored: PartlyRestored?
    /// The restore left some untracked files in place: nothing says whether they are older than the message.
    public var filesKept: Bool?

    public struct PartlyRestored: Codable, Equatable, Sendable {
        public var folder: String, backupDir: String
    }

    public init(refused: String? = nil, filesRestored: Bool? = nil, filesRollbackIncomplete: Bool? = nil, filesPartlyRestored: PartlyRestored? = nil,
                filesKept: Bool? = nil) {
        self.refused = refused; self.filesRestored = filesRestored; self.filesRollbackIncomplete = filesRollbackIncomplete
        self.filesPartlyRestored = filesPartlyRestored; self.filesKept = filesKept
    }

    public init(_ r: LinkJSON) {
        if r["ok"].isTrue {
            let left = r["value"]["filesPartlyRestored"]
            self.init(filesRestored: r["value"]["filesRestored"].optBool, filesRollbackIncomplete: r["value"]["filesRollbackIncomplete"].optBool,
                      filesPartlyRestored: left["folder"].optString.flatMap { f in left["backupDir"].optString.map { PartlyRestored(folder: f, backupDir: $0) } },
                      filesKept: r["value"]["filesKeptOfUnknownAge"].isTrue ? true : nil)
            return
        }
        let f = r["refusal"]
        switch f["code"].string {
        case "agent_session_operation_unknown": self.init(refused: "outcome-unknown")
        case "structured_agent_session_unsupported": self.init(refused: "unsupported")
        default: self.init(refused: f["details"]["rewindReason"].optString ?? f["rewindReason"].optString ?? "refused")
        }
    }
}

extension OrcaLinkConnection {
    /// A structured chat's write: the envelope (operation id, the fence the client saw, the payload's fingerprint)
    /// plus `fields`. `fingerprintMethod` differs from `method` for prompt answers (`agentSession.respondTo:approval`).
    public func chatWrite(_ method: String, fingerprintMethod: String? = nil, sessionId: String, fence: Int64?,
                          fields: [String: Any], operationId: String = ChatFingerprint.operationId(),
                          timeout: TimeInterval = 15) async throws -> ChatWrite {
        ChatWrite(try await chatMutation(method, fingerprintMethod: fingerprintMethod, sessionId: sessionId, fence: fence, fields: fields,
                                         operationId: operationId, timeout: timeout))
    }

    /// The write's reply as the host gave it (`chatWrite` reads the usual parts).
    func chatMutation(_ method: String, fingerprintMethod: String? = nil, sessionId: String, fence: Int64?, fields: [String: Any],
                      operationId: String = ChatFingerprint.operationId(), timeout: TimeInterval) async throws -> LinkJSON {
        var params = fields
        params["envelope"] = [
            "sessionId": sessionId, "clientOperationId": operationId,
            "expectedRuntimeFence": fence.map { NSNumber(value: $0) } ?? NSNull(),
            "payloadFingerprint": ChatFingerprint.of(method: fingerprintMethod ?? method, sessionId: sessionId, fields: fields),
        ] as [String: Any]
        return try await call(method, params: params, timeout: timeout)
    }

    /// One chat's live stream: `snapshot`, then `batch`/`reset` frames (`ChatFrame`), items whole (each batch carries
    /// an item's current state). Where the host advertises live-text viewers, this stream is one that says it is shown,
    /// so a reply's text grows while the agent writes it; elsewhere a reply arrives when it is saved. `promptSuggestions`
    /// (sent only where the host advertises it): the stream carries the chat's suggested reply, as Orca's composer shows it.
    /// `appends`: the caller puts each frame through a `ChatAppends`, which makes its items whole again.
    public func subscribeChat(_ sessionId: String, promptSuggestions: Bool = false, appends: Bool = false) -> LinkSubscription {
        var params: [String: Any] = ["sessionId": sessionId]
        var caps: [String: Any] = [:]
        if supports(ChatCapability.liveText) { caps["liveTextViewer"] = ["id": UUID().uuidString.lowercased(), "shown": true, "seq": 0] }
        if appends && supports(ChatCapability.textAppend) { caps["textAppend"] = 1 }
        if promptSuggestions && supports(HostCapability.promptSuggestions) { caps["promptSuggestions"] = 1 }
        if !caps.isEmpty { params["capabilities"] = caps }
        return subscribe(LinkMethod.subscribe, params: params)
    }

    /// Ends only this stream on the host (its request id), never another reader of the same chat on this connection
    /// (the board's suggestion reader may hold one).
    public func unsubscribeChat(_ sessionId: String, subscriptionId: String) async {
        _ = try? await call(LinkMethod.unsubscribe, params: ["sessionId": sessionId, "subscriptionId": subscriptionId], timeout: 5)
    }

    /// A page of older history, ending before `cursor`.
    public func chatHistory(_ sessionId: String, before cursor: ChatCursor, limit: Int = 40) async throws -> ChatPage {
        let r = try await call(ChatMethod.history, params: ["sessionId": sessionId, "direction": "before", "cursor": cursor.json, "limit": limit])
        return ChatPage(r["page"])
    }

    /// A message (text, then images by their host path), queued when the chat is busy and the host can queue.
    /// `continuing`: the usage-limited turn this message continues (Continue on the limit's card), named where the host
    /// takes it. `operationId`: the host takes a message sent again under the same id only once.
    public func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String] = [], queue: Bool,
                         continuing: String? = nil, operationId: String? = nil) async throws -> ChatWrite {
        try await chatSend(sessionId, fence: fence, text: text, imagePaths: imagePaths, queue: queue, continuing: continuing, operationId: operationId,
                           behindTurn: false)
    }

    /// `behindTurn`: a queued message the person wrote while a turn ran, said where the host takes it.
    public func chatSend(_ sessionId: String, fence: Int64?, text: String, imagePaths: [String], queue: Bool, continuing: String?,
                         operationId: String?, behindTurn: Bool) async throws -> ChatWrite {
        var blocks: [[String: Any]] = []
        let stored = text.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
        if !stored.isEmpty { blocks.append(["type": "text", "text": stored]) }
        for p in imagePaths { blocks.append(["type": "image-ref", "path": p]) }
        var fields: [String: Any] = ["body": ["kind": "message", "role": "user", "blocks": blocks]]
        if queue { fields["delivery"] = "queue-if-active" }
        if queue, behindTurn, supports(ChatCapability.behindTurn) { fields["writtenBehindTurn"] = true }
        if let continuing, supports(ChatCapability.limitContinuation) { fields["usageLimitContinuationOfTurnItemId"] = continuing }
        // Orca answers an idle chat's send only once its agent took the message, and holds it for up to 120 s
        // (a cold start): a shorter wait here reports a failure for a message that was delivered.
        return try await chatWrite(ChatMethod.send, sessionId: sessionId, fence: fence, fields: fields,
                                   operationId: operationId ?? ChatFingerprint.operationId(), timeout: 130)
    }

    /// Stop: whatever the chat has in flight.
    public func chatCancel(_ sessionId: String, fence: Int64?) async throws -> ChatWrite {
        try await chatWrite(ChatMethod.cancel, sessionId: sessionId, fence: fence, fields: [:])
    }

    public func chatDeleteQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite {
        try await chatWrite(ChatMethod.queuedDelete, sessionId: sessionId, fence: fence, fields: ["messageId": messageId])
    }

    /// Sends a queued message now: the host steers it into the running turn, or interrupts the turn and sends it.
    public func chatSendQueued(_ sessionId: String, fence: Int64?, messageId: String) async throws -> ChatWrite {
        try await chatWrite(ChatMethod.queuedSend, sessionId: sessionId, fence: fence, fields: ["messageId": messageId])
    }

    /// Send all: the queued messages (`messageIds`, in order, as of the queue's `revision`) go as one message.
    /// `liveTurnId`: the running turn it joins, where the host advertises `queue-batch-live.v1`.
    public func chatSendAllQueued(_ sessionId: String, fence: Int64?, revision: String, messageIds: [String],
                                  liveTurnId: String?) async throws -> ChatWrite {
        var batch: [String: Any] = ["revision": revision, "messageIds": messageIds]
        if let liveTurnId { batch["liveTurnId"] = liveTurnId }
        return try await chatWrite(ChatMethod.queuedSendAll, sessionId: sessionId, fence: fence, fields: ["batch": batch])
    }

    /// An approval's answer: one of its options. `feedback`: the person's words sent with a decline, for an approval
    /// that takes them (`declineFeedback`); part of the fingerprint as written (the host hashes it verbatim).
    public func chatApprove(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, optionId: String,
                            feedback: String? = nil) async throws -> ChatWrite {
        var fields: [String: Any] = ["itemId": itemId, "expectedRevision": revision, "optionId": optionId]
        if let feedback, !feedback.isEmpty { fields["feedback"] = feedback }
        return try await chatWrite(ChatMethod.respondToApproval, fingerprintMethod: "agentSession.respondTo:approval", sessionId: sessionId, fence: fence,
                                   fields: fields)
    }

    /// Turns the host's automatic continue of a usage-limited turn off, or back on. Not a journal write: no envelope.
    public func chatLimitContinue(_ sessionId: String, turnItemId: String, resetsAt: Double, on: Bool) async throws {
        _ = try await call(on ? ChatMethod.resumeLimitContinue : ChatMethod.cancelLimitContinue,
                           params: ["sessionId": sessionId, "turnItemId": turnItemId, "resetsAt": resetsAt])
    }

    /// A question's answers. Without `agent-session.question-answers.v1` one option id is sent (the first answer's).
    public func chatAnswer(_ sessionId: String, fence: Int64?, itemId: String, revision: Int64, answers: [ChatAnswer]) async throws -> ChatWrite {
        var fields: [String: Any] = ["itemId": itemId, "expectedRevision": revision]
        if supports(ChatCapability.questionAnswers) {
            fields["answers"] = answers.map(\.json)
        } else {
            guard let id = answers.first?.optionIds.first else { throw RPCError(code: "unsupported", message: "This computer takes one option only.") }
            fields["optionId"] = id
        }
        return try await chatWrite(ChatMethod.respondToQuestion, fingerprintMethod: "agentSession.respondTo:question", sessionId: sessionId,
                                   fence: fence, fields: fields)
    }

    public func chatSetOption(_ sessionId: String, fence: Int64?, key: String, value: String) async throws -> ChatWrite {
        try await chatWrite(ChatMethod.setOption, sessionId: sessionId, fence: fence, fields: ["key": key, "value": value])
    }

    /// Takes the chat back to before `itemId`, one of the person's messages, as of the journal's `epoch`. `restoreFiles`
    /// goes only where the host advertises `rewind-files.v1`. The host may start an agent at rest first, so it gets as
    /// long as Orca's phone gives it. A lost reply reads as `outcome-unknown`: the rewind may have run.
    public func chatRewind(_ sessionId: String, fence: Int64?, itemId: String, epoch: String, restoreFiles: Bool?) async throws -> ChatRewind {
        var fields: [String: Any] = ["itemId": itemId, "expectedEpoch": epoch]
        if let restoreFiles, supports(ChatCapability.rewindFiles) { fields["restoreFiles"] = restoreFiles }
        do {
            return ChatRewind(try await chatMutation(ChatMethod.rewind, sessionId: sessionId, fence: fence, fields: fields, timeout: 195))
        } catch let e as RPCError where ["runtime_timeout", "remote_runtime_unavailable", "invalid_runtime_response"].contains(e.code) {
            return ChatRewind(refused: "outcome-unknown")
        }
    }

    /// nil when the files can go back to `itemId` too, else why not (`no-checkpoint`, `non-git`, `workspace-busy`,
    /// `capture-failed`, `checkpoint-unavailable`, `unsupported`).
    public func chatRewindCheckpoint(_ sessionId: String, itemId: String) async throws -> String? {
        let r = try await call(ChatMethod.rewindCheckpoint, params: ["sessionId": sessionId, "itemId": itemId], timeout: 30)
        return r["canRestoreFiles"].isTrue ? nil : r["reason"].optString ?? "checkpoint-unavailable"
    }

    /// Tells the host the chat was read up to `cursor`. Not a journal write: no envelope.
    public func chatRead(_ sessionId: String, upTo cursor: ChatCursor) async throws {
        _ = try await call(ChatMethod.acknowledgeAttention, params: ["sessionId": sessionId, "observedCursor": cursor.json])
    }

    /// Tells the host the chat's `model`, `effort` or `ultracode` pick (under `modelId`, the chat's model), after the chat took it.
    public func chatRememberPick(_ sessionId: String, agent: String, modelId: String, key: String, value: String) async throws {
        _ = try await call(ChatMethod.rememberPicks, params: [
            "type": "apply-picks", "agent": agent, "sessionId": sessionId,
            "picks": [["modelId": modelId, "optionId": key, "value": key == "ultracode" ? value == "true" : value] as [String: Any]],
        ], timeout: 10)
    }

    /// A new chat in a workspace (`worktree`: `id:<worktree id>`). Returns its session id.
    public func chatCreate(worktree: String, agent: String) async throws -> String {
        let sessionId = UUID().uuidString.lowercased()
        let fields: [String: Any] = ["worktree": worktree, "agent": agent]
        let w = try await chatWrite(ChatMethod.create, sessionId: sessionId, fence: nil, fields: fields, timeout: 60)
        switch w {
        case .accepted(let v): return v["sessionId"].optString ?? sessionId
        case .refused(_, let message): throw RPCError(code: "refused", message: message)
        }
    }

    /// Stores a file on the host for a message; returns its host path. 384 KiB per part, as Orca's phone sends.
    public func chatUpload(_ sessionId: String, name: String, bytes: Data) async throws -> String {
        let start = try await call(ChatMethod.uploadStart, params: ["sessionId": sessionId, "name": name, "byteLength": bytes.count])
        guard let uploadId = start["uploadId"].optString else { throw RPCError(code: "invalid_runtime_response", message: "No upload id.") }
        do {
            var offset = 0
            repeat {
                let part = bytes.subdata(in: offset..<min(bytes.count, offset + 384 * 1024))
                _ = try await call(ChatMethod.uploadAppend, params: ["uploadId": uploadId, "offset": offset, "contentBase64": part.base64EncodedString()], timeout: 60)
                offset += part.count
            } while offset < bytes.count
            let done = try await call(ChatMethod.uploadCommit, params: ["uploadId": uploadId], timeout: 60)
            guard let path = done["path"].optString else { throw RPCError(code: "invalid_runtime_response", message: "No stored path.") }
            return path
        } catch {
            _ = try? await call(ChatMethod.uploadAbort, params: ["uploadId": uploadId], timeout: 5)
            throw error
        }
    }
}

extension OrcaLinkConnection {
    /// One item whole ("Show full output").
    public func chatItem(_ sessionId: String, itemId: String) async throws -> ChatItem {
        ChatItem(try await call(ChatMethod.item, params: ["sessionId": sessionId, "itemId": itemId], timeout: 30)["item"])
    }

    /// The chat's `/` commands and skills.
    public func chatCommands(_ sessionId: String) async throws -> [ChatCommand] {
        try await call(ChatMethod.commands, params: ["sessionId": sessionId])["commands"].array.map(ChatCommand.init)
    }

    /// The model and modes the next turn uses, and the models it may switch to.
    public func chatOptions(_ sessionId: String) async throws -> ChatOptions {
        ChatOptions(try await call(ChatMethod.options, params: ["sessionId": sessionId]), permissionModes: supports(ChatCapability.permissionModes))
    }

    /// Whether the computer's Orca shows each turn's changed files (its `nativeChatTurnDiffSummary`): on unless it says off, as an
    /// older host, which leaves the setting out, or one that doesn't answer.
    public func chatTurnDiffs() async -> Bool {
        guard let on = (try? await call(ChatMethod.settings, timeout: 5))?["settings"].object["nativeChatTurnDiffSummary"] as? Bool else { return true }
        return on
    }

    /// What the chat's `agent` (Claude Code, Codex) on this computer is too old for, and the release that fixes it. Nothing for a
    /// workspace over SSH: its chats run the CLI of that other computer.
    public func chatCli(worktree: String, agent: String) async throws -> ChatCli {
        let row = try? await call(ChatMethod.worktreeShow, params: ["worktree": worktree], timeout: 15)
        if row?["worktree"]["hostId"].string.hasPrefix("ssh:") == true { return ChatCli() }
        return ChatCli(try await call(ChatMethod.cliCheck, params: ["agents": [agent], "refreshModelList": true], timeout: 120), agent: agent)
    }

    /// Updates that CLI, joining an update already under way. nil once it is done, else the end of what the updater said.
    public func chatCliUpdate(agent: String) async throws -> String? {
        let r = try await call(ChatMethod.cliUpdate, params: ["agent": agent], timeout: 32 * 60)
        return r["ok"].isTrue ? nil : String(r["output"].string.trimmingCharacters(in: .whitespacesAndNewlines).suffix(2000))
    }

    /// A `::orca-visual` page's HTML (at most 512 KiB on the host). nil when the host has none by that name.
    public func chatVisual(_ sessionId: String, file: String) async throws -> String? {
        let r = try await call(ChatMethod.readVisual, params: ["sessionId": sessionId, "file": file], timeout: 30)
        return r["ok"].isTrue ? r["html"].optString : nil
    }

    /// An image a visual names (`src` as the page wrote it), read in parts. nil when refused (not found, too large).
    public func chatVisualImage(_ sessionId: String, src: String, maxBytes: Int = 4 * 1024 * 1024) async throws -> (data: Data, mime: String)? {
        var data = Data(), mime = "image/png", offset = 0
        repeat {
            var params: [String: Any] = ["sessionId": sessionId, "src": src, "maxBytes": maxBytes]
            if offset > 0 { params["offset"] = offset }
            let r = try await call(ChatMethod.readVisualImage, params: params, timeout: 30)
            guard r["ok"].isTrue, let part = Data(base64Encoded: r["base64"].string), !part.isEmpty else { return nil }
            data.append(part)
            mime = r["mimeType"].optString ?? mime
            offset += part.count
            if offset >= r["sizeBytes"].int { break }
        } while data.count < maxBytes
        return (data, mime)
    }

    /// A file stored with a message (an attached image), for its preview. nil when it is not an image.
    public func chatAttachment(path: String) async throws -> (data: Data, mime: String)? {
        let r: LinkJSON
        do { r = try await call(ChatMethod.attachmentRead, params: ["path": path], timeout: 30) } catch let e as RPCError where e.message == ChatImages.tooLarge && supports(ChatCapability.attachmentParts) {
            return try await ChatImages.parts { try await self.call(ChatMethod.attachmentPart, params: $0.merging(["path": path]) { $1 }, timeout: 30) }
                .map { ($0.data, ChatImages.mime(path)) }
        }
        guard r["isImage"].isTrue || r["mimeType"].string.hasPrefix("image/"), let d = Data(base64Encoded: r["content"].string) else { return nil }
        return (d, r["mimeType"].optString ?? "image/png")
    }

    /// An image on the chat's host that isn't in the attachment store (`worktree`: `id:<worktree id>`), whole in one
    /// reply, or in parts when it is too large for one. nil when it is not an image; a refusal (not allowed, too large on a
    /// host that reads no parts, which answers as if none were asked) throws.
    public func chatHostImage(worktree: String, path: String) async throws -> (data: Data, mime: String)? {
        let at = ["worktree": worktree, "path": path], r: LinkJSON
        do { r = try await call(ChatMethod.readChatImage, params: at, timeout: 30) } catch let e as RPCError where e.message == ChatImages.tooLarge {
            return try await ChatImages.parts { try await self.call(ChatMethod.readChatImage, params: ["worktree": worktree, "path": path, "range": $0], timeout: 30) }
                .map { ($0.data, $0.mime ?? ChatImages.mime(path)) }
        }
        guard r["isImage"].isTrue, let mime = r["mimeType"].optString, let d = Data(base64Encoded: r["content"].string) else { return nil }
        return (d, mime)
    }

    /// The chat's account usage (`/usage`). The host gives the agent 40 s; a refusal or a timeout reads as `failed`.
    public func chatAccountUsage(_ sessionId: String) async -> ChatUsage {
        guard let r = try? await call(ChatMethod.accountUsage, params: ["sessionId": sessionId], timeout: 45) else { return ChatUsage(LinkJSON(nil)) }
        return ChatUsage(r)
    }

    /// The bots `@` offers: `bots.list`'s unpaused ones, in its order, with what each is for (`bots.roster`, read again
    /// each time, as Orca mobile does; without it, no purposes).
    public func chatMentionBots(timeout: TimeInterval) async throws -> [ChatMentionBot] {
        async let roster = try? call(ChatMethod.botsRoster, params: ["withoutChats": true], timeout: min(timeout, 10))
        let list = try await call(LinkMethod.botsList, params: [String: Any](), timeout: timeout)
        return ChatMentionBot.offered(list: list, roster: await roster)
    }

    public var chatPeer: ChatPeer {
        ChatPeer(serverKey: Base64.decodeLenient(credential.hostPublicKeyB64).map(ChatPeer.fingerprint),
                 installationId: hostStatus?.raw["hostDescriptor"]["installationId"].optString, machineName: hostStatus?.raw["machineName"].optString)
    }

    /// The servers this host is paired to; none from a host without the method.
    public func chatPairedServers(timeout: TimeInterval) async throws -> [ChatPairedServer] {
        ChatPairedServer.list(try await call(ChatMethod.pairedServers, params: [String: Any](), timeout: timeout))
    }

    /// One bot's chats a pick can name (`bots.chats`): those that take mail now, not the asking chat; the Home Chat first,
    /// then the newest.
    public func chatMentionBotChats(botId: String, callerSessionId: String) async throws -> [ChatMentionChat] {
        let rows = try await call(ChatMethod.botChats, params: ["botId": botId, "callerSessionId": callerSessionId], timeout: 15)["chats"].array
        return rows.filter { !$0["closed"].isTrue && !$0["self"].isTrue && !$0["id"].string.isEmpty }
            .map { ChatMentionChat(id: $0["id"].string, title: $0["title"].optString, home: $0["home"].isTrue, at: $0["lastActivityAt"].int) }
            .sorted { $0.home != $1.home ? $0.home : $0.at > $1.at }
    }

    /// The workspace's files and folders (`dir/`) for `query`, as the host ranks them (at most 32).
    public func chatMentionFiles(worktree: String, query: String, limit: Int = 16) async throws -> [String] {
        try await call(ChatMethod.searchPaths, params: ["worktree": worktree, "query": String(query.prefix(256)), "limit": min(limit, 32)], timeout: 15)["files"]
            .array.compactMap { $0["relativePath"].optString }
    }

    /// The host's chat agents (for a new chat), in its order.
    public func chatAgents() async throws -> [String] {
        try await call(ChatMethod.agents, params: [String: Any]())["agents"].array.compactMap { $0["agent"].optString }
    }
}

// MARK: Models

public struct ChatCursor: Codable, Equatable, Sendable {
    public var epoch: String
    public var sequence: Int64
    public init(epoch: String, sequence: Int64) { self.epoch = epoch; self.sequence = sequence }
    public init?(_ j: LinkJSON) {
        guard let e = j["epoch"].optString, !j["sequence"].isNull else { return nil }
        epoch = e; sequence = j["sequence"].int
    }
    public var json: [String: Any] { ["epoch": epoch, "sequence": sequence] }
}

/// One answer to one question of a question card.
public struct ChatAnswer: Codable, Equatable, Sendable {
    public var questionId: String
    public var optionIds: [String]
    public var other: String?
    public init(questionId: String, optionIds: [String], other: String? = nil) { self.questionId = questionId; self.optionIds = optionIds; self.other = other }
    var json: [String: Any] {
        var o: [String: Any] = ["questionId": questionId, "optionIds": optionIds]
        if let other, !other.isEmpty { o["other"] = other }
        return o
    }
}

public struct ChatOption: Codable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var description: String?
    /// `allow_once`, `allow_always`, `reject_once`, `reject_always`, or nil.
    public var intent: String?
    public init(_ j: LinkJSON) {
        id = j["id"].string; label = j["label"].string; description = j["description"].optString; intent = j["intent"].optString
    }
}

public struct ChatQuestion: Codable, Equatable, Sendable {
    public var id: String
    public var question: String
    public var header: String?
    public var multiSelect: Bool
    public var options: [ChatOption]
    /// Set when the question takes free text (its own id for the answer's `other`).
    public var freeText: Bool
    public init(_ j: LinkJSON) {
        id = j["id"].string; question = j["question"].string; header = j["header"].optString
        multiSelect = j["multiSelect"].isTrue; options = j["options"].array.map(ChatOption.init)
        freeText = j["freeTextQuestionId"].optString != nil
    }
}

/// A file a step changed: from a `diff` item, or from an Edit/Write/MultiEdit tool call's input.
public struct ChatEdit: Codable, Equatable, Sendable {
    public var path: String
    public var added: Int
    public var removed: Int
    /// Unified-diff lines (`+…`, `-…`, ` …`), possibly cut.
    public var patch: String
    /// The host kept only part of the diff (`added` and `removed` count it whole).
    public var cut: Bool?

    /// Counts a patch's added and removed lines (not its `+++`/`---` headers).
    public init(path: String, patch: String) {
        self.path = path; self.patch = patch
        var a = 0, r = 0
        for line in patch.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("+++") || line.hasPrefix("---") { continue }
            if line.hasPrefix("+") { a += 1 } else if line.hasPrefix("-") { r += 1 }
        }
        added = a; removed = r
    }

    /// What a tool call changed: the diff its result reported against the real file (`editPatch`, newer hosts), so a file
    /// written again shows only what changed; else, or when the host left the rows out, what its input says.
    static func of(call b: LinkJSON) -> ChatEdit? {
        guard var e = of(tool: b["name"].string, input: b["input"]) else { return nil }
        let p = b["editPatch"], hunks = p["hunks"].array, whole = p["cut"]
        if !hunks.isEmpty {
            let rows = hunks.flatMap { $0["lines"].array.map(\.string) }
            e.path = p["filePath"].optString ?? e.path
            e.patch = hunks.map { h in
                (["@@ -\(h["oldStart"].int),\(h["oldLines"].int) +\(h["newStart"].int),\(h["newLines"].int) @@"] + h["lines"].array.map(\.string)).joined(separator: "\n")
            }.joined(separator: "\n")
            e.added = rows.count { $0.hasPrefix("+") }
            e.removed = rows.count { $0.hasPrefix("-") }
        }
        if !whole.isNull {
            e.added = Int(whole["added"].int); e.removed = Int(whole["removed"].int)
            // Without the diff's rows the input shows the change whole, unless it replaced many places and names one.
            e.cut = !hunks.isEmpty || b["input"]["replace_all"].isTrue ? true : nil
        }
        return e
    }

    /// What a Claude edit tool changed, from its input; nil for other tools.
    static func of(tool: String, input: LinkJSON) -> ChatEdit? {
        let o = input.object
        guard let path = (o["file_path"] as? String) ?? (o["notebook_path"] as? String) else { return nil }
        func lines(_ s: String?, _ mark: String) -> [String] {
            guard let s, !s.isEmpty else { return [] }
            return s.split(separator: "\n", omittingEmptySubsequences: false).dropLast(s.hasSuffix("\n") ? 1 : 0).map { mark + $0 }
        }
        switch tool {
        case "Write": return ChatEdit(path: path, patch: lines(o["content"] as? String, "+").joined(separator: "\n"))
        case "Edit": return ChatEdit(path: path, patch: (lines(o["old_string"] as? String, "-") + lines(o["new_string"] as? String, "+")).joined(separator: "\n"))
        case "MultiEdit":
            let edits = (o["edits"] as? [[String: Any]]) ?? []
            return ChatEdit(path: path, patch: edits.flatMap { lines($0["old_string"] as? String, "-") + lines($0["new_string"] as? String, "+") }.joined(separator: "\n"))
        default: return nil
        }
    }
}

/// The person's own Claude Code or Codex on the chat's computer (`agentCliUpdate.check`; Orca's own copy never shows here).
public struct ChatCli: Codable, Equatable, Sendable {
    public struct Model: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var minVersion: String
    }
    public var installed: String?
    /// The newest release, when the installed one is behind it, and the models only it brings.
    public var latest: String?
    public var models: [Model] = []
    /// Orca can install it; else what the person can do: a command to run, a page to open, or only the reason.
    public var runnable = false
    public var command: String?
    public var url: String?
    public var why: String?

    public init() {}
    public init(_ j: LinkJSON, agent: String) {
        func models(_ j: LinkJSON) -> [Model] {
            j["models"].array.compactMap { m in m["id"].optString.map { Model(id: $0, name: m["name"].optString ?? $0, minVersion: m["minVersion"].string) } }
        }
        installed = j["installed"][agent].optString
        if let u = j["updates"].array.first(where: { $0["agent"].string == agent }) {
            installed = u["installedVersion"].optString
            latest = u["latestVersion"].optString
            self.models = models(u)
            runnable = u["runnable"].isTrue
            if !runnable {
                let c = u["command"].optString
                why = u["message"].optString
                if why == nil { if c?.range(of: #"^https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil { url = c } else { command = c } }
            }
        }
        // The channel it was installed from does not have them yet: the command that switches to one that does, when there is.
        if self.models.isEmpty, let lag = j["channelLags"].array.first(where: { $0["agent"].string == agent }) {
            installed = lag["installedVersion"].optString
            self.models = models(lag)
            (runnable, command, url, why) = (false, lag["switchCommand"].optString, nil, nil)
        }
    }
}

/// A model refused because the person's own CLI is too old for it (`failure.cliTooOld`). `needs`: the version that runs it;
/// `has`: the one that was refused.
public struct ChatCliTooOld: Codable, Equatable, Sendable {
    public var model: String
    public var agent: String
    public var needs: String?
    public var has: String?
    init?(_ j: LinkJSON) {
        guard let m = j["model"].optString, let a = j["agent"].optString else { return nil }
        model = m; agent = a; needs = j["minVersion"].optString; has = j["cliVersion"].optString
    }
}

/// A person who wrote through a chat app (Slack, Teams…), by the id the agent tags them with (`<@U…>`).
public struct ChatPerson: Codable, Equatable, Sendable {
    public var id: String
    public var name: String?

    /// A message's `asker`. A plugin's people are tagged `person:` and their id as in a web address.
    init?(asker a: LinkJSON) {
        guard let id = a["userId"].optString, ["slack", "lark", "discord", "teams", "plugin"].contains(a["source"].string) else { return nil }
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-.")
        self.id = a["source"].string == "plugin" ? "person:" + (id.addingPercentEncoding(withAllowedCharacters: plain) ?? id) : id
        name = a["name"].optString
    }

    /// The page's `askers`: the latest people of the whole chat.
    init?(_ j: LinkJSON) {
        guard let id = j["id"].optString else { return nil }
        self.id = id; name = j["name"].optString
    }
}

/// A file a bot sent to its chat app. `path`: the chat's own copy on the host, nil when it kept none.
public struct ChatSentFile: Codable, Equatable, Sendable {
    public var name: String
    public var path: String?

    /// The files a status row's frame carries (Orca's `bot-sent-files.v1`); nil for any other row, or one cut short.
    static func list(_ frame: LinkJSON) -> [ChatSentFile]? {
        guard frame["provider"].string == "orca", frame["kind"].string == "bot-sent-files.v1" else { return nil }
        return (try? JSONDecoder().decode([ChatSentFile].self, from: Data(frame["payload"]["head"].string.utf8)))?.nilIfEmpty
    }
}

/// One journal item, flattened to what a chat view draws. `kind` is the body's kind (`message`, `tool-call`,
/// `diff`, `approval`, `question`, `status`, `turn`, or another the board shows as nothing).
public struct ChatItem: Codable, Equatable, Sendable {
    public var id: String
    public var rev: Int64
    public var seq: Int64
    public var idx: Int64
    /// Host clock, ms.
    public var at: Int64
    public var kind: String
    /// A subagent's row (the board folds it into the steps).
    public var sub: Bool
    /// The turn this row belongs to (its turn item's id), or nil for the thread's own rows (a person's message).
    public var turn: String?
    // message
    /// `user`, `assistant` or `reasoning`.
    public var role: String?
    public var text: String?
    /// Image paths on the host (`image-ref` blocks with a path) and URLs; on a tool call, the images it showed the
    /// agent (`ChatImages.viewed`).
    public var images: [String]?
    /// The copy a tool call returned with the image file it read (`images`' one), for when that file can't be read: gone
    /// since, or on the computer the agent's tools run on. `readImagePaths`; hosts before it file it in `outputImagePaths`.
    public var imageCopy: String?
    /// `running` while the text still streams.
    public var state: String?
    /// Reasoning Claude marked as words to the person between its steps (Orca's `narration`): shown as a reply is.
    public var narration: Bool?
    /// A message another agent sent through Orca (mail, a Dispatch's task) or an automation's run: who sent it and
    /// what. nil for what the person typed, and on hosts that don't say.
    public var from: ChatFrom?
    /// Who wrote it, for a message that came through a chat app.
    public var asker: ChatPerson?
    /// The person's own message, whole enough to be taken back by a rewind (Orca's `nativeChatRowOffersRewind`); whether it
    /// opened its turn is read with the turn's `opener`.
    public var rewindable: Bool?
    // tool-call
    public var name: String?
    /// One line about the call: its command, file, pattern or URL.
    public var summary: String?
    /// What the call was for, in the agent's words (Claude's Bash sends one); nil when it has none or it reads as a
    /// command itself.
    public var description: String?
    /// How a failed call ended, when not by its own fault (`interrupted`: a stop cut it short).
    public var endedAs: String?
    /// A failed command's exit code, and how long the call took (ms), when the agent said them.
    public var exitCode: Int64?
    public var took: Int64?
    public var output: String?
    /// The output or patch was cut for this copy (`agentSession.item` has it whole).
    public var truncated: Bool?
    /// The files a step changed (a diff item, or an edit tool's call).
    public var edits: [ChatEdit]?
    // approval / question
    public var title: String?
    public var detail: String?
    /// What an approval asks to run, as the host shows it (often JSON).
    public var code: String?
    public var options: [ChatOption]?
    public var questions: [ChatQuestion]?
    /// `pending`, `resolved` or `cancelled`.
    public var resolution: String?
    /// The option ids picked (an approval's one; a question's answers).
    public var picked: [String]?
    /// What an approval asks about beyond its call: `plan` (with `plan`, the plan's Markdown, and `planFile`), `url`, or a
    /// kind a newer host wrote.
    public var subject: String?
    /// The plan's Markdown: a plan approval's, or a status row's plan document (Orca's Plan card, `plan-document`).
    public var plan: String?
    public var planFile: String?
    /// A `url` approval's page (a sign-in to open), and whether the agent said the work there finished (`completedAt`).
    public var url: String?
    public var urlFinished: Bool?
    /// The approval takes the person's words with its decline (`feedback` on respondToApproval).
    public var declineFeedback: Bool?
    /// The words sent with the answer.
    public var feedback: String?
    // status
    /// A usage limit ended the turn: `{window, resetsAt}` as the host gave them (either may be missing).
    public var limit: ChatLimitHit?
    /// A compaction row: the sizes around it, or why it failed.
    public var compaction: ChatCompaction?
    /// A switch of agent or model inside the chat (Orca's switch divider).
    public var switched: ChatSwitch?
    /// A row shown by its name with its text folded: Codex's own `configuration` or `deprecation` notice, or the chat going
    /// on in a new agent session (`sessionContinued`; `sessionNotRestored` when the earlier messages did not come along), or
    /// what the person's own hook told the agent (`hook`, the text its words alone).
    public var notice: String?
    /// The person's own CLI is too old for the model.
    public var cliTooOld: ChatCliTooOld?
    /// The provider's safety check stopped the reply: the phone says what helps in its chat.
    public var safetyStop: Bool?
    /// The agent could not start, for a reason no setup step fixes: old news once it has run again.
    public var startFailed: Bool?
    /// Files a bot sent to its chat app (Slack, Telegram…) mid-turn; `text` is then the words that went with them.
    public var sentFiles: [ChatSentFile]?
    /// A `/clear`, or the end of the history a fork copied: no rewind goes past it.
    public var rewindFloor: Bool?
    /// A reply ended here and the agent went on in the same turn (a subagent's answer woke it): Orca's `reply-boundary` marker.
    public var replyEnd: Bool?
    // turn
    /// The turn's own id (what Send all names to join it); `compact:…` for a command's turn.
    public var turnId: String?
    /// The message that opened the turn, by the host's id for it.
    public var opener: String?
    public var startedAt: Int64?
    public var endedAt: Int64?
    /// The provider's verdict on the turn (`success`, `failure`, `cancellation`, …), when it gave one.
    public var outcome: String?

    public init(_ j: LinkJSON) {
        id = j["itemId"].string; rev = j["revision"].int; seq = j["sequence"].int; idx = j["sequenceIndex"].int
        at = j["observedAt"].int; sub = j["agentId"].optString != nil
        turn = j["turnScope"]["turnItemId"].optString
        let b = j["body"]
        kind = b["kind"].string
        let cut = j["shortened"].isTrue
        switch kind {
        case "message":
            role = b["role"].optString
            let blocks = b["blocks"].array
            text = blocks.filter { $0["type"].string == "text" }.map { $0["text"].string }.joined(separator: "\n\n")
            let imgs = blocks.filter { $0["type"].string == "image-ref" }.compactMap { $0["path"].optString ?? $0["url"].optString }
            images = imgs.isEmpty ? nil : imgs
            // Only reasoning rows say `running`; a reply still being written has no `completedAt` yet.
            state = b["state"].optString
            truncated = cut ? true : nil
            if role == "reasoning", !blocks.isEmpty, blocks.allSatisfy({ $0["type"].string == "text" && $0["presentation"].string == "narration" }) { narration = true }
            if role == "user" {
                text = Self.codexAnswers(text ?? "") ?? text
                from = ChatFrom(b, text: text ?? "", shortened: cut)
                asker = ChatPerson(asker: b["asker"])
                let own = from == nil && !sub && b["origin"].string != "automation-run" && ["command", "sentAs", "asker"].allSatisfy { b[$0].isNull }
                if own, j["turnScope"]["kind"].string != "unknown", blocks.allSatisfy({ $0["type"].string != "image-ref" || $0["path"].optString != nil }) { rewindable = true }
            }
        case "tool-call":
            name = b["name"].optString
            summary = Self.summary(b["input"])
            description = Self.description(b["input"])
            state = b["state"].optString
            endedAs = b["endedAs"].optString
            exitCode = b["exitCode"].isNull ? nil : b["exitCode"].int
            took = b["durationMs"].isNull ? nil : b["durationMs"].int
            output = b["output"]["head"].optString
            truncated = b["output"]["truncated"].isTrue || cut ? true : nil
            edits = ChatEdit.of(call: b).map { [$0] }
            let stored = b["outputImagePaths"].array.compactMap(\.optString)
            images = ChatImages.viewed(tool: name ?? "", input: b["input"], state: state, stored: stored).nilIfEmpty
            if let file = images?.first, !stored.contains(file) { imageCopy = b["readImagePaths"].array.compactMap(\.optString).first ?? stored.first }
        case "diff":
            let patch = b["patch"]["head"].string
            let paths = b["paths"].array.compactMap(\.optString)
            edits = paths.count > 1 ? Self.split(patch, paths) : [ChatEdit(path: b["path"].string, patch: patch)]
            truncated = b["patch"]["truncated"].isTrue || cut ? true : nil
        case "approval":
            title = b["title"].optString ?? b["displayName"].optString
            name = b["toolName"].optString
            detail = b["description"].optString ?? b["decisionReason"].optString
            code = b["detail"].optString
            options = b["options"].array.map(ChatOption.init)
            resolution = b["resolution"]["state"].optString
            picked = b["resolution"]["selectedOptionId"].optString.map { [$0] }
            feedback = b["resolution"]["feedback"].optString
            subject = b["subject"]["kind"].optString
            if subject == "plan" { plan = b["subject"]["text"].optString; planFile = b["subject"]["filePath"].optString }
            if subject == "url" { url = b["subject"]["url"].optString; urlFinished = b["subject"]["completedAt"].isNull ? nil : true }
            declineFeedback = b["declineFeedback"].isTrue ? true : nil
        case "question":
            title = b["question"].optString
            var qs = b["questions"].array.map(ChatQuestion.init)
            if qs.isEmpty {
                // An older single question: the card's own options.
                var q = ChatQuestion(LinkJSON(["id": b["freeTextQuestionId"].optString ?? "q", "question": b["question"].string,
                                               "multiSelect": false, "options": b["options"].raw ?? []]))
                q.freeText = b["freeTextQuestionId"].optString != nil
                qs = [q]
            }
            questions = qs
            resolution = b["resolution"]["state"].optString
            let answered = b["resolution"]["answers"].array.flatMap { $0["optionIds"].array.compactMap(\.optString) }
            picked = answered.isEmpty ? b["resolution"]["selectedOptionId"].optString.map { [$0] } : answered
        case "status":
            text = b["text"].optString
            let frame = b["providerFrame"]
            // `orca`: a subagent's answer woke the agent; `codex`: a message steered into the turn came after a whole reply.
            if ["orca", "codex"].contains(frame["provider"].string), frame["kind"].string == "reply-boundary" { replyEnd = true }
            // A provider's event with no words of its own is saved under its name (`orca · reply-boundary`): nothing to read,
            // as in Orca, unless it asks something or Claude's answer to a local command rides in it.
            if !frame.isNull, b["presentation"].isNull, b["tone"].isNull, b["failure"].isNull, !frame["kind"].string.hasPrefix("request:"),
               frame["kind"].string != "message:system:local_command_output", text == "\(frame["provider"].string) · \(frame["kind"].string)" { text = nil }
            if !b["contextClear"].isNull || b["presentation"].string == "forked-from" { rewindFloor = true }
            let failure = b["failure"]
            cliTooOld = ChatCliTooOld(failure["cliTooOld"])
            if id.removingPercentEncoding?.hasPrefix("orca:start-failure:") == true, cliTooOld == nil,
               !["notSignedIn", "claudeAccountFolderMissing", "cliMissing", "modelNotSelected"].contains(failure["kind"].string) { startFailed = true }
            // A Stop hook sent the agent back to work: the reply before it was an answer.
            if b["presentation"].string == "hook-sent-back" {
                replyEnd = true
                let head = "Stop hook feedback"
                if let t = text, t.hasPrefix(head) {
                    let said = t.dropFirst(head.count).drop { $0 == ":" || $0 == "." }.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !said.isEmpty { notice = "hook"; text = said }
                }
            }
            switch failure["kind"].string {
            case "usageLimitReached":
                let l = failure["usageLimit"]
                limit = ChatLimitHit(window: l["window"].optString, resetsAt: ChatUsage.number(l["resetsAt"]))
            case "compactionFailed", "compactionUnconfirmed":
                // `{text, audience}`: only the provider's words for a person are shown (a `log` is not); a bare string on older hosts.
                let d = failure["detail"]
                compaction = ChatCompaction(failed: true, detail: d["audience"].string == "log" ? nil : d["text"].optString ?? d.optString)
            case "providerSafetyStopped": safetyStop = true
            case "sessionNotRestored": notice = "sessionNotRestored"
            case "sessionRestoredWithHistory", "sessionBackendChanged", "sessionReplacedForMcpServers": notice = "sessionContinued"
            default:
                if b["presentation"].isNull, failure.isNull, b["orcaStop"].isNull, b["providerFrame"]["provider"].string == "codex" {
                    notice = ["notification:configWarning": "configuration", "notification:deprecationNotice": "deprecation"][b["providerFrame"]["kind"].string]
                }
                if ["harness-switched", "model-switched"].contains(b["presentation"].string) { switched = ChatSwitch(b["harnessSwitch"]) }
                if b["presentation"].string == "plan-document" { plan = text }
                if let files = ChatSentFile.list(b["providerFrame"]) {
                    sentFiles = files
                    // The host's text is the words, then a line naming the files.
                    let line = "Sent " + files.map(\.name).joined(separator: ", ")
                    if let t = text, t.hasSuffix(line) { text = String(t.dropLast(line.count)).trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                if b["presentation"].string == "compaction" {
                    let c = b["compaction"]
                    compaction = ChatCompaction(before: ChatUsage.number(c["tokensBefore"]), after: ChatUsage.number(c["tokensAfter"]),
                                                idle: c["idle"].isTrue ? true : nil)
                }
            }
        case "turn":
            state = b["state"].optString
            turnId = b["turnId"].optString
            opener = b["userItemId"].optString
            outcome = b["outcome"].optString
            startedAt = b["startedAt"].isNull ? nil : b["startedAt"].int
            endedAt = b["completedAt"].isNull ? nil : b["completedAt"].int
        default: break
        }
    }

    /// Codex's tagged answers to its questions as each question quoted over its answer; nil for any other text.
    static func codexAnswers(_ s: String) -> String? {
        let tag = "send_user_message_question_reply>", body = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard body.hasPrefix("<" + tag), body.hasSuffix("</" + tag), body.utf8.count >= 2 * tag.utf8.count + 3,
              let rows = try? JSONDecoder().decode([[String: String]].self, from: Data(body.dropFirst(tag.count + 1).dropLast(tag.count + 2).utf8)), !rows.isEmpty else { return nil }
        let said = rows.compactMap { r -> String? in
            guard let q = r["question"], let a = r["answer"], !(q + a).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return q.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { "> " + $0 }.joined(separator: "\n") + "\n\n" + a
        }
        return said.count == rows.count ? said.joined(separator: "\n\n") : nil
    }

    /// A page's or batch's items. A message the agent never took (its submission `rejected`) can't be rewound to.
    /// shortcut: a rejection that comes without its item is seen on the next page; until then the host refuses in words.
    static func list(_ j: LinkJSON) -> [ChatItem] {
        let rejected = Set(j["submissions"].array.filter { $0["dispatchState"].string == "rejected" }.map { "orca:" + $0["clientMessageId"].string })
        return j["items"].array.map { var it = ChatItem($0); if rejected.contains(it.id) { it.rewindable = nil }; return it }
    }

    /// A diff naming several files: its patch split at each `diff --git` header, each part named by the path its
    /// header ends with.
    static func split(_ patch: String, _ paths: [String]) -> [ChatEdit] {
        var parts: [[Substring]] = []
        for line in patch.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("diff --git ") || parts.isEmpty { parts.append([]) }
            parts[parts.count - 1].append(line)
        }
        return parts.enumerated().map { i, lines in
            let head = lines.first.map(String.init) ?? ""
            let path = paths.first { head.hasSuffix($0) } ?? (parts.count == paths.count ? paths[i] : paths.joined(separator: ", "))
            return ChatEdit(path: path, patch: lines.joined(separator: "\n"))
        }
    }

    /// The first telling field of a tool's input, on one line.
    static func summary(_ input: LinkJSON) -> String? {
        let o = input.object
        for k in ["command", "file_path", "notebook_path", "path", "target_file", "target_directory", "pattern", "url", "query", "description", "prompt", "skill"] {
            if let s = o[k] as? String, !s.isEmpty { return k == "command" ? commandLine(s) : oneLine(s) }
        }
        if let qs = o["questions"] as? [[String: Any]], let q = qs.first?["question"] as? String { return oneLine(q) }
        if let s = input.raw as? String { return oneLine(s) }
        return nil
    }

    /// A command cut to what it runs, as Orca's rows show it: without the `cd`, `set`, assignment and comment lines on its way there
    /// (a `cd` whose path runs code stays), its first line only, "…" for the lines after it.
    static func commandLine(_ s: String) -> String {
        let whole = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let setup = #"^(?:cd[ \t]+(?:"[^"`(]*"|'[^']*'|[^\s;&|"'`()<>]+)[ \t]*(?:&&|;|\n)|#[^\n]*(?:\n|$)|(?:export[ \t]+)?[A-Za-z_]\w*=(?:[\w./:$@%+~-]*|"[\w./:$@%+~ -]*"|'[^'\n]*')[ \t]*\n|set(?:[ \t]+[-+]\w+(?:[ \t]+[a-z]+)?)+[ \t]*(?:&&|;|\n))\s*"#
        var text = whole
        while let r = text.range(of: setup, options: .regularExpression) { text.removeSubrange(r) }
        if text.isEmpty { text = whole }
        text = text.replacingOccurrences(of: #"[ \t]\\\n[ \t]*"#, with: " ", options: .regularExpression)
        return oneLine(text) + (text.contains(where: \.isNewline) ? " …" : "")
    }

    /// The agent's own words for a call (`input.description`), unless they read as shell: Orca's test for text a person
    /// wouldn't write as a label (shell marks, an assignment, a path).
    static func description(_ input: LinkJSON) -> String? {
        guard let d = (input.object["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty,
              d.range(of: #"(?:&&|\|\||[;|<>`]|\$\(|\$\{|^\s*[\w.-]+=|^\s*[~/.])"#, options: .regularExpression) == nil else { return nil }
        return oneLine(d)
    }

    static func oneLine(_ s: String) -> String {
        let line = s.split(whereSeparator: \.isNewline).first.map(String.init) ?? s
        return line.count > 200 ? String(line.prefix(200)) + "…" : line
    }
}

/// Where a usage limit stopped a turn: which window (`session`, `weekly`, `weeklyModel`, `credits`) and when it resets
/// (Unix ms), when the provider said.
public struct ChatLimitHit: Codable, Equatable, Sendable {
    public var window: String?
    public var resetsAt: Double?
}

/// A compaction row: the context sizes the provider reported around it (`idle`: done while the chat was idle), or
/// that it failed (`detail`: the provider's words).
public struct ChatCompaction: Codable, Equatable, Sendable {
    public var before: Double?
    public var after: Double?
    public var idle: Bool?
    public var failed: Bool?
    public var detail: String?
    public init(before: Double? = nil, after: Double? = nil, idle: Bool? = nil, failed: Bool? = nil, detail: String? = nil) {
        self.before = before; self.after = after; self.idle = idle; self.failed = failed; self.detail = detail
    }
}

/// A switch divider's two ends (`AgentSessionHarnessSwitchRow`): the agents, their models (ids, and labels when the
/// host had them) and, on rows that say it, when the change was made and where (`composer`, `settings`, `cli`). A row
/// without `at` is an older, agent-only one.
public struct ChatSwitch: Codable, Equatable, Sendable {
    public var fromAgent: String
    public var toAgent: String
    public var fromModel: String?
    public var toModel: String?
    public var fromModelLabel: String?
    public var toModelLabel: String?
    public var via: String?
    public var at: Double?

    init?(_ j: LinkJSON) {
        guard let from = j["fromAgent"].optString, let to = j["toAgent"].optString else { return nil }
        fromAgent = from; toAgent = to
        fromModel = j["fromModel"].optString; toModel = j["toModel"].optString
        fromModelLabel = j["fromModelLabel"].optString; toModelLabel = j["toModelLabel"].optString
        via = j["changedBy"]["via"].optString
        at = ChatUsage.number(j["changedBy"]["at"])
    }
}

/// What `agentSession.subscribeStatus` says of a usage-limited chat: the host's automatic continue for the turn the
/// limit stopped (`state`: `scheduled`, `cancelled`, `failed` or `off`; `continueAt`, a later reset the account still
/// shows spent, or an earlier one after an account switch; `limitedAccount`, the account it moved to that is out
/// too), and `switching`, the turn Orca is moving to another saved account.
public struct ChatLimit: Codable, Equatable, Sendable {
    public var turnItemId: String?
    public var resetsAt: Double?
    public var continueAt: Double?
    public var limitedAccount: String?
    /// When the host expects to continue sooner, once another account's limit resets.
    public var switchResetAt: Double?
    public var state: String?
    public var switching: String?

    /// nil when the summary says neither.
    public init?(summary s: LinkJSON) {
        let c = s["usageLimitContinue"]
        switching = s["usageLimitSwitch"]["turnItemId"].optString
        turnItemId = c["turnItemId"].optString
        guard turnItemId != nil || switching != nil else { return nil }
        resetsAt = ChatUsage.number(c["resetsAt"])
        continueAt = ChatUsage.number(c["continueAt"])
        limitedAccount = c["limitedAccount"].optString
        switchResetAt = ChatUsage.number(c["switchResetAt"])
        state = c["state"].optString
    }

    /// One status frame's news: each chat it names and what it now says (nil: nothing, or the chat is gone).
    /// `snapshot` and `status` carry whole summaries; `removed` drops chats.
    public static func changes(_ f: LinkJSON) -> [(sessionId: String, limit: ChatLimit?)] {
        switch f["type"].string {
        case "snapshot": return f["sessions"].array.compactMap { s in s["sessionId"].optString.map { ($0, ChatLimit(summary: s)) } }
        case "status": return f["session"]["sessionId"].optString.map { [($0, ChatLimit(summary: f["session"]))] } ?? []
        case "removed": return f["sessionIds"].array.compactMap(\.optString).map { ($0, nil) }
        default: return []
        }
    }
}

/// What the agent is doing beyond its items, from a frame's `activity` (`{turnId, text, retry}`): whether it is
/// compacting its context (Orca's own words for it) and the provider retry it waits on, which the chat draws as a
/// running row.
public enum ChatActivity {
    /// nil when the frame doesn't say (keep what it was).
    public static func compacting(_ f: LinkJSON) -> Bool? {
        guard f.object.keys.contains("activity") else { return nil }
        return f["activity"]["text"].string.trimmingCharacters(in: .whitespacesAndNewlines) == "Compacting the conversation"
    }

    /// The retry the frame's activity names; nil for none (or when the frame doesn't say: read it with `compacting`).
    public static func retry(_ f: LinkJSON) -> ChatRetry? { ChatRetry(f["activity"]["retry"]) }
}

/// What a frame says of the whole chat, beyond the items it carries.
public enum ChatHead {
    /// The newest turn's record (`latestTurn`), which may be on an older page than any item sent; nil when there is none or
    /// the host doesn't say. Its `seq` is before every item's: its place among them is not known.
    public static func turn(_ f: LinkJSON) -> ChatItem? {
        let t = f["page"]["latestTurn"].isNull ? f["latestTurn"] : f["page"]["latestTurn"]
        guard let id = t["itemId"].optString else { return nil }
        return ChatItem(LinkJSON(["itemId": id, "revision": 0, "sequence": -1, "sequenceIndex": 0, "observedAt": t["observedAt"].int,
                                  "body": t["turn"].object.merging(["kind": "turn"]) { $1 }] as [String: Any]))
    }

    /// How far the journal goes with this frame; nil when it doesn't say.
    public static func cursor(_ f: LinkJSON) -> ChatCursor? {
        ChatCursor(f["batch"]["cursor"]) ?? ChatCursor(f["page"]["liveCursor"]) ?? ChatCursor(f["page"]["window"]["newest"])
    }
}

/// A provider retry the agent waits on (`AgentSessionTurnRetryActivity`): why (`rate_limited`, `server_error`, and on
/// newer hosts `connection_error` and `temporary_error`), the HTTP status a temporary error carried, the try out of
/// how many, and when the next one is (host epoch ms). Each but the kind is nil when the provider doesn't say.
public struct ChatRetry: Codable, Equatable, Sendable {
    public var kind: String
    public var httpStatus: Int?
    public var attempt: Int?
    public var maxAttempts: Int?
    public var retryAt: Double?

    public init(kind: String, httpStatus: Int? = nil, attempt: Int? = nil, maxAttempts: Int? = nil, retryAt: Double? = nil) {
        self.kind = kind; self.httpStatus = httpStatus; self.attempt = attempt; self.maxAttempts = maxAttempts; self.retryAt = retryAt
    }

    init?(_ j: LinkJSON) {
        guard let kind = j["kind"].optString else { return nil }
        func int(_ k: String) -> Int? { ChatUsage.number(j[k]).flatMap { Int(exactly: $0) } }
        self.init(kind: kind, httpStatus: int("httpStatus"), attempt: int("attempt"), maxAttempts: int("maxAttempts"), retryAt: ChatUsage.number(j["retryAt"]))
    }
}

/// The images a tool call showed the agent, as Orca draws them under a run (`nativeChatToolRunViewedImages`): the
/// raster file a finished file read names (Claude's `Read` of a screenshot), else what the call returned
/// (`outputImagePaths`, copies in the attachment store). A shell read (`cat x.png`) hands the agent text, not a picture.
public enum ChatImages {
    /// Orca's read tools (`nativeChatToolCategory` `read`).
    static let readTools: Set<String> = ["read", "read_file", "view_file"]
    static let raster: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "avif", "bmp", "ico"]
    /// The attachment store's folder name (`AGENT_SESSION_ATTACHMENTS_DIR_NAME`).
    static let storeDir = "agent-session-attachments"

    /// What a host says of an image that doesn't fit in one reply.
    static let tooLarge = "file_too_large"
    /// A part's bytes, the most a host gives at once; and the most an image may have in all.
    static let part = 256 * 1024, most = 20 * 1024 * 1024

    /// An image read in parts, all of the same version of the file (the host refuses one that changed). `read` gets `offset`,
    /// `length` and, after the first, `expectedSnapshot`. nil when it is over `most`.
    static func parts(_ read: ([String: Any]) async throws -> LinkJSON) async throws -> (data: Data, mime: String?)? {
        var data = Data(), snapshot: String?, mime: String?
        while true {
            var ask: [String: Any] = ["offset": data.count, "length": part]
            if let snapshot { ask["expectedSnapshot"] = snapshot }
            let r = try await read(ask)
            guard r["size"].int <= most else { return nil }
            guard let bytes = Data(base64Encoded: r["contentBase64"].string), !bytes.isEmpty, snapshot == nil || r["snapshot"].optString == snapshot else {
                throw RPCError(code: "invalid_runtime_response", message: "The image came in parts that don't fit.")
            }
            data.append(bytes)
            snapshot = r["snapshot"].optString
            mime = mime ?? r["mimeType"].optString
            if r["eof"].isTrue { return (data, mime) }
        }
    }

    static func mime(_ path: String) -> String { let e = ext(path); return "image/" + (e == "jpg" ? "jpeg" : e) }

    public static func viewed(tool: String, input: LinkJSON, state: String?, stored: [String]) -> [String] {
        let o = input.object
        let path = readTools.contains(tool.lowercased()) && o["command"] == nil
            ? (o["file_path"] ?? o["filePath"] ?? o["path"]) as? String : nil
        guard let path, isAbsolute(path), raster.contains(ChatImages.ext(path)) else { return stored }
        return state == "completed" ? [path] : []
    }

    /// A path in Orca's attachment store (read with `agentSessionAttachment.read`); any other with `files.readChatImage`.
    public static func isStored(_ path: String) -> Bool {
        path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).contains { $0 == storeDir }
    }

    static func isAbsolute(_ p: String) -> Bool {
        p.hasPrefix("/") || p.hasPrefix("\\\\") || p.range(of: #"^[A-Za-z]:[\\/]"#, options: .regularExpression) != nil
    }

    static func ext(_ p: String) -> String {
        let name = p.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? p
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        return name[name.index(after: dot)...].lowercased()
    }
}

/// Who sent a message that isn't the person's, from the message's `from` (Orca's agent message source) or its
/// `automationRun`. Orca writes these on the host; a newer kind this build can't read still marks the message as an
/// agent's (`kind` `agent`).
public struct ChatFrom: Codable, Equatable, Sendable {
    /// `mail` (orchestration mail: a report, a question, a status, a handoff), `task` (a Dispatch's task), `automation`
    /// (an automation's run), or `agent` (another kind).
    public var kind: String
    public var senders: [ChatSender]
    /// Each mail the message carries (several when they arrived together), in order.
    public var mail: [ChatMail]?
    /// An automation's name.
    public var name: String?

    public init(kind: String, senders: [ChatSender], mail: [ChatMail]? = nil, name: String? = nil) {
        self.kind = kind; self.senders = senders; self.mail = mail; self.name = name
    }

    /// nil when the message body has neither `from` nor an automation's run: the person's.
    public init?(_ body: LinkJSON, text: String, shortened: Bool) {
        if body["origin"].string == "automation-run", !body["automationRun"].isNull {
            let run = body["automationRun"]
            self.init(kind: "automation", senders: [], name: run["automation"]["name"].optString)
            return
        }
        let f = body["from"]
        guard f["kind"].string == "agent" else { return nil }
        let senders = f["senders"].array.compactMap(ChatSender.init)
        let o = f["orchestration"]
        switch o["message"].string {
        case "mail-notice":
            let mail = o["messages"].array.map { ChatMail($0, text: text, shortened: shortened) }
            self.init(kind: "mail", senders: senders, mail: mail.isEmpty ? nil : mail)
        case "task": self.init(kind: "task", senders: senders)
        default: self.init(kind: "agent", senders: senders)
        }
    }
}

/// One sender of an agent message.
public struct ChatSender: Codable, Equatable, Sendable {
    /// Its mail address (`orca_session_id:…`, `term_…`, `run:…`, `dispatch:…`, a script's own name).
    public var address: String
    /// What Orca called it when it wrote (a chat's title, a bot's name).
    public var name: String?
    /// Its agent (`claude`, `codex`, …), when Orca knew.
    public var agent: String?
    /// A bot, and its avatar as Orca stores it (an emoji, `mascot:<id>` or `upload:<version>`).
    public var bot: Bool?
    public var avatar: String?
    /// Orca's message has no tile colour, so the board fills these in for a mascot it draws: the id, the tile's
    /// colour, and whether it is dark (the mascot gets its rim).
    public var mascot: String?
    public var tile: String?
    public var rim: Bool?
    /// The paired computer it wrote from, by the name it gave.
    public var host: String?

    public init?(_ j: LinkJSON) {
        guard let a = j["party"]["address"].optString else { return nil }
        address = a
        name = j["name"].optString
        agent = j["agent"].optString.flatMap { $0 == "unknown" ? nil : $0 }
        bot = j["bot"].isTrue ? true : nil
        avatar = j["botAvatar"].optString
        host = j["host"].optString
    }

    public init(address: String, name: String? = nil, agent: String? = nil) { self.address = address; self.name = name; self.agent = agent }
}

/// One orchestration mail inside an agent message: the fields Orca's ranges (UTF-16 offsets into the message's text)
/// cut out, and its type from the header line above `Subject:`.
public struct ChatMail: Codable, Equatable, Sendable {
    /// The sender's address.
    public var from: String
    /// Its place in the message's senders, when several of them share that address (a reused terminal).
    public var sender: Int?
    /// `worker_done`, `question`, `status`, `handoff`, `escalation`, … nil when the header doesn't say.
    public var type: String?
    public var subject: String
    /// The body, then the payload as a code block (Orca's own instructions to a bot are left out).
    public var body: String

    public init(from: String, type: String?, subject: String, body: String) { self.from = from; self.type = type; self.subject = subject; self.body = body }

    init(_ m: LinkJSON, text: String, shortened: Bool) {
        from = m["from"].string
        sender = m["senderIndex"].isNull ? nil : Int(m["senderIndex"].int)
        let u = Array(text.utf16)
        let limit = shortened && text.hasSuffix("…") ? u.count - 1 : u.count
        func cut(_ r: LinkJSON) -> (start: Int, text: String)? {
            let pair = r.array
            guard pair.count == 2, !pair[0].isNull, !pair[1].isNull else { return nil }
            let a = Int(pair[0].int), b = Int(pair[1].int)
            guard a >= 0, b >= a, shortened || b <= limit else { return nil }
            guard a < limit else { return (a, "") }
            return (a, String(decoding: u[a..<min(b, limit)], as: UTF16.self))
        }
        let c = m["content"]
        let s = cut(c["subject"])
        subject = Self.collapseReplies(s?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        type = s.flatMap { Self.type(u, before: $0.start) }
        var parts: [String] = []
        if let b = cut(c["body"])?.text, !b.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(b) }
        if let p = cut(c["payload"])?.text, !p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !p.hasPrefix("{\"botRequest\":"), !Self.orcasOwn(p) {
            let fence = String(repeating: "`", count: max(3, Self.longestRun(p) + 1))
            parts.append("\(fence)\n\(p)\n\(fence)")
        }
        body = parts.joined(separator: "\n\n")
    }

    /// What Orca writes in a payload for itself: the fields that tell it, then those that may stand beside them.
    private static let orcaPayloads: [(own: Set<String>, beside: Set<String>)] = [
        (["aboutRequest"], []), (["botAnswer", "requestId"], ["aboutRequest"]), (["botRequestNotice"], ["aboutRequest"]), (["workerSettings"], []),
        (["botItems"], ["itemOwner", "ownerSourced", "images", "askedInConversation", "isFor"]),
        (["sideChatHandover", "botId", "reason"], ["runIds", "dispatchIds", "itemNumbers", "automationIds", "questionMessageIds", "incomingRequestIds"]),
        (["automationId", "runId", "notice", "promptId"], ["chatSessionId", "what"]),
        (["automationId", "runId", "notice", "turnItemId", "waitedMs"], ["chatSessionId"]),
        (["automationId", "runId", "notice", "blockedReason"], ["terminalPaneKey", "what"]),
    ]

    /// Whether a payload holds nothing a person would read; one with any other field is shown whole.
    static func orcasOwn(_ payload: String) -> Bool {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else { return false }
        let keys = Set(o.keys)
        return orcaPayloads.contains { $0.own.isSubset(of: keys) && keys.isSubset(of: $0.own.union($0.beside)) }
    }

    /// The `(type) ────` the header line ends with, the line just above `Subject: `.
    static func type(_ u: [UTF16.CodeUnit], before start: Int) -> String? {
        let prefix = Array("Subject: ".utf16)
        let p = start - prefix.count
        guard p >= 1, Array(u[p..<start]) == prefix, u[p - 1] == 10 else { return nil }
        var i = p - 2
        while i >= 0, u[i] != 10 { i -= 1 }
        let line = String(decoding: u[(i + 1)..<(p - 1)], as: UTF16.self)
        guard line.hasSuffix(") ────"), let open = line.dropLast(") ────".count).lastIndex(of: "(") else { return nil }
        let t = String(line[line.index(after: open)..<line.index(line.endIndex, offsetBy: -") ────".count)])
        return !t.isEmpty && t.allSatisfy { $0.isLowercase || $0 == "_" } ? t : nil
    }

    /// "Re: Re: Re: x" as "Re: x".
    static func collapseReplies(_ s: String) -> String {
        var rest = Substring(s), n = 0
        while true {
            let t = rest.drop { $0 == " " || $0 == "\t" }
            guard t.lowercased().hasPrefix("re:") else { break }
            let after = t.dropFirst(3)
            guard after.isEmpty || after.first!.isWhitespace else { break }
            rest = after; n += 1
        }
        return n < 2 ? s : "Re: " + rest.drop { $0 == " " || $0 == "\t" }
    }

    static func longestRun(_ s: String) -> Int {
        var best = 0, cur = 0
        for c in s { if c == "`" { cur += 1; best = max(best, cur) } else { cur = 0 } }
        return best
    }
}

/// A `/` command or skill.
public struct ChatCommand: Codable, Equatable, Sendable {
    public var name: String
    /// `command` or `skill`.
    public var kind: String
    /// The skill's title as its author wrote it (Codex's, often localized), when it differs from the name.
    public var displayName: String?
    public var description: String?
    public var hint: String?
    public init(_ j: LinkJSON) {
        name = j["name"].string; kind = j["kind"].optString ?? "command"; displayName = j["displayName"].optString
        description = j["description"].optString; hint = j["argumentHint"].optString
    }
}

/// A bot `@` offers. `avatar`: `bots.list`'s reference (`mascot:…`, `upload:…`, an emoji) or nil;
/// `avatarColor`: its mascot's tile.
public struct ChatMentionBot: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var purpose: String?
    public var avatar: String?
    public var avatarColor: String?
    public init(id: String, name: String, purpose: String? = nil, avatar: String? = nil, avatarColor: String? = nil) {
        self.id = id; self.name = name; self.purpose = purpose; self.avatar = avatar; self.avatarColor = avatarColor
    }

    /// `bots.list`'s unpaused bots, with `bots.roster`'s `specialty` as their purpose.
    public static func offered(list: LinkJSON, roster: LinkJSON?) -> [ChatMentionBot] {
        if list["botsEnabled"].optBool == false { return [] }
        let purposes = Dictionary((roster?["bots"].array ?? []).compactMap { b in b["specialty"].optString.map { (b["id"].string, $0) } }, uniquingKeysWith: { a, _ in a })
        return list["bots"].array.compactMap { b in
            guard let id = b["id"].optString, let name = b["name"].optString, !b["paused"].isTrue else { return nil }
            return ChatMentionBot(id: id, name: name, purpose: purposes[id], avatar: b["avatar"].optString, avatarColor: b["avatarColor"].optString)
        }
    }
}

/// A host as other hosts know it: the fingerprint of its key (what their `pairedServerAsks.servers` calls `serverKey`),
/// its installation id (what a `@client:` mention names), and what it calls itself.
public struct ChatPeer: Equatable, Sendable {
    public var serverKey: String?
    public var installationId: String?
    public var machineName: String?
    public init(serverKey: String? = nil, installationId: String? = nil, machineName: String? = nil) {
        self.serverKey = serverKey; self.installationId = installationId; self.machineName = machineName
    }
    /// Orca's `fingerprintOrchestrationPeer`: sha256 of the key's bytes, base64url without padding.
    static func fingerprint(_ key: [UInt8]) -> String {
        Base64.encode(E2EECrypto.sha256(key)).replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// A server a host is paired to. `asks`: its Orca can message agents on the hosts paired to it.
public struct ChatPairedServer: Equatable, Sendable {
    public var environmentId: String
    public var name: String?
    public var key: String
    public var asks: Bool
    public init(environmentId: String, name: String? = nil, key: String, asks: Bool) {
        self.environmentId = environmentId; self.name = name; self.key = key; self.asks = asks
    }
    public static func list(_ j: LinkJSON) -> [ChatPairedServer] {
        j["servers"].array.compactMap { s in
            guard let id = s["environmentId"].optString, let key = s["serverKey"].optString else { return nil }
            return ChatPairedServer(environmentId: id, name: s["serverName"].optString, key: key, asks: s["supported"].isTrue)
        }
    }
}

/// One of a bot's chats `@` offers; `id` is its Orca session id. `at`: last activity, ms since 1970.
public struct ChatMentionChat: Codable, Equatable, Sendable {
    public var id: String
    public var title: String?
    public var home: Bool
    public var at: Int64
    public init(id: String, title: String?, home: Bool, at: Int64) { self.id = id; self.title = title; self.home = home; self.at = at }
}

public struct ChatChoice: Codable, Equatable, Sendable {
    public var value: String
    public var label: String
    /// A model the picker folds under More models (`ChatOptions.listed`).
    public var older: Bool?
}

/// What the composer's chips switch (`agentSession.setOption` keys `model`, `effort`, `ultracode`, `permissionMode`, `interactionMode`).
public struct ChatOptions: Codable, Equatable, Sendable {
    public var model: String?
    /// The model that answers in place of `model` while that one can't (Claude's own fallback, an OMP chat's retry).
    public var answering: String?
    public var models: [ChatChoice]
    /// The reasoning effort the next turn uses: the chat's pick, else what the agent reports, else the model's default.
    public var effort: String?
    /// The current model's effort levels, weakest first; empty when the host or the model offers none.
    public var efforts: [ChatChoice]
    /// Claude's Ultracode, a switch beside the level (the model row's `ultracodeAtAnyLevel`); nil where the host has it as a level or not at all.
    public var ultracode: Bool?
    /// nil when the host offers no permission modes.
    public var permissionMode: String?
    public var permissionModes: [String]
    /// "Plan first": nil when the agent has no plan mode, else whether it is on.
    public var plan: Bool?
    /// "queue": the agent can't take a message mid-turn, so Send now interrupts; "inject" steers in; nil on older hosts.
    public var steering: String?
    /// The host reads this chat's account usage (`/usage`, with `ChatCapability.accountUsage`).
    public var accountUsage: Bool
    /// The chat can go back to an earlier message (`ChatCapability.rewind` says whether a phone may ask). An earlier
    /// rewind still in doubt counts: the host settles it and says so when asked.
    public var rewind: Bool
    /// Rows up to this sequence came along from another computer: none can be gone back to.
    public var inheritedThrough: Int64?
    /// false: the computer's Orca is set not to show each turn's changed files (`chatTurnDiffs`).
    public var turnDiffs: Bool?

    public init(_ j: LinkJSON, permissionModes offered: Bool) {
        let cur = j["current"]
        let id = cur["model"].optString
        model = id
        models = Self.listed(j["models"].array, current: id)
        let current = j["models"].array.first { $0["id"].optString == id }
        let other = cur["answeringModel"].optString ?? cur["fallbackModel"].optString
        answering = id == nil || other == id || other == current?["resolvedModel"].optString ? nil : other
        let levels = ((current?["efforts"].array ?? []) + (current?["chatEfforts"].array ?? [])).compactMap { e in
            e["value"].optString.map { ChatChoice(value: $0, label: e["label"].optString ?? $0) }
        }
        // The host still lists the switch as a level, for older clients, and an older chat holds it as one: Extra high with it on.
        let beside = current?["ultracodeAtAnyLevel"].isTrue == true
        efforts = Self.ordered(levels.filter { !beside || $0.value != "ultracode" })
        let level = cur["effort"].optString ?? cur["reportedEffort"].optString ?? current?["defaultEffort"].optString
        effort = efforts.isEmpty ? nil : beside && level == "ultracode" ? "xhigh" : level
        ultracode = !beside ? nil : cur["ultracode"].isNull ? level == "ultracode" : cur["ultracode"].isTrue
        permissionMode = offered ? cur["permissionMode"].optString : nil
        permissionModes = permissionMode == nil ? [] : ["ask", "accept-edits", "auto", "full-access"]
        plan = cur["interactionMode"].optString.map { $0 == "plan" }
        steering = j["steering"].optString
        accountUsage = j["accountUsage"].isTrue
        rewind = j["rewind"]["supported"].isTrue || j["rewind"]["reason"].string == "outcome-unknown"
        inheritedThrough = j["rewind"]["inheritedThrough"].isNull ? nil : j["rewind"]["inheritedThrough"].int
    }

    /// The models as Orca's pickers list Claude's: a release older than its family's newest is `older`, and so is another
    /// name for a listed release (`opusplan`); the family's short name (`opus`) is left out, unless the chat uses it. The
    /// default is never folded. Only rows that say which model they run (`resolvedModel`) take part.
    static func listed(_ rows: [LinkJSON], current: String?) -> [ChatChoice] {
        /// `claude-haiku-4-5-20251001` as (`haiku`, 4.5); the 1M-context rows are a family of their own (`haiku[1m]`).
        func release(_ m: LinkJSON) -> (family: String, version: [Int])? {
            let id = m["id"].string, wide = id.hasSuffix("[1m]") ? "[1m]" : ""
            guard let runs = m["resolvedModel"].optString, id == runs || id == runs + "[1m]" else { return nil }
            let parts = id.dropLast(wide.count).split(separator: "-"), numbers = parts.dropFirst(2).compactMap { Int($0) }.filter { $0 < 1000 }
            guard parts.count > 2, parts[0] == "claude", Int(parts[1]) == nil, let major = numbers.first else { return nil }
            return (parts[1] + wide, [major, numbers.dropFirst().first ?? 0])
        }
        let releases = rows.map(release)
        return zip(rows, releases).compactMap { m, own in
            guard let id = m["id"].optString else { return nil }
            var choice = ChatChoice(value: id, label: m["label"].optString ?? id)
            if m["isDefault"].isTrue { return choice }
            if let own {
                if releases.contains(where: { $0?.family == own.family && own.version.lexicographicallyPrecedes($0!.version) }) { choice.older = true }
            } else if let target = zip(rows, releases).first(where: { $0.0["id"].optString == m["resolvedModel"].optString })?.1 {
                if target.family == id, id != current { return nil }
                choice.older = true
            }
            return choice
        }
    }

    static let effortRank = ["none", "off", "minimal", "low", "medium", "high", "xhigh", "max", "ultra"]

    /// Agents may list levels strongest first: known names go weakest first, others keep their place, `default` last.
    static func ordered(_ levels: [ChatChoice]) -> [ChatChoice] {
        var seen = Set<String>()
        let unique = levels.filter { seen.insert($0.value).inserted }
        let rank = { (c: ChatChoice) in effortRank.firstIndex(of: c.value.lowercased()) }
        let body = unique.filter { $0.value.lowercased() != "default" }
        var known = body.filter { rank($0) != nil }.sorted { rank($0)! < rank($1)! }.makeIterator()
        return body.map { rank($0) == nil ? $0 : known.next()! } + unique.filter { $0.value.lowercased() == "default" }
    }
}

/// `agentSession.accountUsage`: which account the chat runs on and its usage windows, in the order Orca shows them.
public struct ChatUsage: Codable, Equatable, Sendable {
    /// `ok`, `unsupported` (with `reason`: `codexVersion` or `apiKeyAuth`) or `failed`.
    public var status: String
    public var reason: String?
    /// The agent the reading is for (`claude`, `codex`, `antigravity`, …).
    public var provider: String?
    public var account: Account?
    public var windows: [Window]
    /// The reading's own state (`ok`, `error`, `unavailable`, …) and the host's words when it failed.
    public var state: String?
    public var error: String?
    /// The chat bills per use (an API key, Google Cloud), so it has no plan windows.
    public var payPerUse: Bool

    /// `kind`: `managed`, `system`, `billing` (with `method`), `shared` or `unknown` (with `reason`).
    public struct Account: Codable, Equatable, Sendable {
        public var kind: String
        public var email: String?
        public var displayName: String?
        public var method: String?
        public var reason: String?
    }

    /// `label`: `5h`, `7d`, `Fable`, a pool's label (`Gemini · 5h`) or the window's length; `resetsAt` in Unix ms.
    public struct Window: Codable, Equatable, Sendable {
        public var label: String
        public var usedPercent: Double
        public var resetsAt: Double?
    }

    public init(_ j: LinkJSON) {
        let st = j["status"].string
        status = ["ok", "unsupported"].contains(st) ? st : "failed"
        reason = j["reason"].optString
        let a = j["account"], limits = j["rateLimits"]
        account = status == "ok" ? Account(kind: a["kind"].optString ?? "unknown", email: a["email"].optString, displayName: a["displayName"].optString,
                                          method: a["method"].optString, reason: a["reason"].optString) : nil
        provider = limits["provider"].optString
        state = limits["status"].optString
        error = limits["error"].optString
        payPerUse = limits["usageMetadata"]["chatBilledMethod"].optString != nil
        windows = status == "ok" ? Self.windows(limits) : []
    }

    static func number(_ j: LinkJSON) -> Double? { j.isNull ? nil : (j.raw as? NSNumber)?.doubleValue }

    /// Orca's sections (`getUsageWindowSections`): pools first, then the month and the week (unless a pool repeats
    /// it); else the 5-hour session, the week, Fable's week and the month. Windows the host did not read are left out.
    static func windows(_ l: LinkJSON) -> [Window] {
        // A window without its length gets its kind's (Orca's fallback).
        func window(_ j: LinkJSON, _ label: String? = nil, minutes fallback: Int = 10080) -> Window? {
            guard let used = number(j["usedPercent"]) else { return nil }
            let m = Int(j["windowMinutes"].int)
            return Window(label: label ?? length(m > 0 ? m : fallback), usedPercent: used, resetsAt: number(j["resetsAt"]))
        }
        let buckets = l["buckets"].array
        if !buckets.isEmpty {
            let weekly = l["weekly"]
            let repeated = !weekly.isNull && buckets.contains {
                $0["windowMinutes"].int == 10080 && number($0["usedPercent"]) == number(weekly["usedPercent"]) && number($0["resetsAt"]) == number(weekly["resetsAt"])
            }
            return (buckets.compactMap { window($0, pool($0)) } + [window(l["monthly"], minutes: 43200)]
                    + (repeated || l["provider"].string == "copilot" ? [] : [window(weekly)])).compactMap { $0 }
        }
        return [window(l["session"], minutes: 300), window(l["weekly"]), window(l["fableWeekly"], "Fable"), window(l["monthly"], minutes: 43200)].compactMap { $0 }
    }

    /// A pool's label: its name, or for a pool of a group the group's short name and the window (`Gemini · 5h`).
    /// shortcut: Orca keeps a group's full name when two groups shorten alike; none do today.
    static func pool(_ b: LinkJSON) -> String {
        guard let group = b["group"].optString else { return b["name"].string }
        let short = group.replacingOccurrences(of: #"\s+models$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+and\s+"#, with: "/", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespaces)
        let m = Int(b["windowMinutes"].int)
        let w = m > 0 ? length(m) : b["windowName"].string.replacingOccurrences(of: #"\s*limit remaining$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        let g = short.isEmpty ? group : short
        return w.isEmpty ? g : "\(g) · \(w)"
    }

    /// A window's length as Orca mobile writes it: 5h, 7d, else minutes, hours, days or weeks.
    static func length(_ m: Int) -> String {
        switch m {
        case 300: return "5h"
        case 10080: return "7d"
        case ..<60: return "\(m)m"
        case _ where m % 10080 == 0: return "\(m / 10080)wk"
        case _ where m % 1440 == 0: return "\(m / 1440)d"
        case _ where m % 60 == 0: return "\(m / 60)h"
        default: return "\(m)m"
        }
    }
}

/// A queued message (sent while the agent was busy).
public struct ChatQueued: Codable, Equatable, Sendable {
    public var id: String
    public var text: String
    /// The agent (a StructuredAgentId like "claude") this message is for, when it differs from the chat's it interrupts.
    public var targetAgent: String?
    /// Send now steered it into the running turn, which has yet to take it in (the host says so only of a waiting,
    /// unheld message).
    public var steers: Bool?
    /// Another agent's mail waiting in the queue: Send all leaves it to be delivered on its own.
    public var mail: Bool?
    /// A send of Orca's own (`automation-run`, `bot-created`, `took-over`, `card-answer`): `text` is then only what it
    /// names (the automation, the workspace), never the words written for the agent.
    public var orca: String?
    /// On the first card, where the host takes Send all: the queue's revision, and why it can't go as one now
    /// (`held`, `command`, `separate`, `settings`, `working`, … Orca's `QUEUE_BATCH_BLOCK_COPY` keys).
    public var batchRevision: String?
    public var batchBlock: String?
    /// A usage limit holds the queue: the host refuses to send this one until the limit's card offers Continue.
    public var limitHeld: Bool?
    /// It waits for the person (the agent gave it back, or its send failed) and never goes by itself.
    public var held: Bool?
    public init(_ j: LinkJSON) {
        held = j["state"].string == "returned" || j["paused"].isTrue ? true : nil
        limitHeld = j["limitHeld"].isTrue ? true : nil
        targetAgent = j["targetAgent"].optString
        steers = j["steers"].isTrue ? true : nil
        mail = j["body"]["from"]["kind"].string == "agent" ? true : nil
        batchRevision = j["batchRevision"].optString
        batchBlock = j["batchBlock"].optString
        id = j["messageId"].optString ?? j["id"].string
        let blocks = j["body"]["blocks"].array + j["blocks"].array
        text = blocks.filter { $0["type"].string == "text" }.map { $0["text"].string }.joined(separator: "\n")
        if text.isEmpty { text = j["text"].string }
        let body = j["body"]
        if let o = body["origin"].optString, ["automation-run", "bot-created", "took-over", "card-answer"].contains(o) {
            orca = o
            text = o == "automation-run" ? body["automationRun"]["automation"]["name"].string : o == "took-over" ? body["tookOver"]["workspace"].string : ""
        }
    }
}

/// A history page, as in `snapshot`/`reset` frames and `agentSession.history`.
public struct ChatPage: Codable, Equatable, Sendable {
    public var items: [ChatItem]
    public var fence: Int64?
    /// The journal's epoch: a rewind starts a new one, and item ids of an older one mean nothing in it.
    public var epoch: String?
    public var hasOlder: Bool
    /// The cursor to read older pages before.
    public var oldest: ChatCursor?
    /// nil when the frame did not say (keep the list); `[]` when it is empty.
    public var queued: [ChatQueued]?
    /// A turn is running.
    public var working: Bool
    /// The background roster (in-session subagents, the worker dock's revision); nil when the page did not say.
    public var tasks: ChatTasks?
    /// The latest people who wrote through a chat app, on the chat's first page; nil from an older host.
    public var askers: [ChatPerson]?
    public init(_ j: LinkJSON) {
        items = ChatItem.list(j)
        askers = j["askers"].array.compactMap { ChatPerson($0) }.nilIfEmpty
        tasks = ChatTasks(frame: j)
        working = j["working"].isTrue
        fence = j["fence"].isNull ? nil : j["fence"].int
        epoch = j["epoch"].optString
        hasOlder = j["hasOlder"].isTrue
        oldest = ChatCursor(j["window"]["oldest"])
        queued = ChatFrame.queued(j)
    }
}

/// One stream's reader of text appends (`agent-session.text-append.v1`): a growing reply or thought comes with an empty
/// text and `textAppend {from, text}`, the new text after the `from` UTF-16 units this stream last sent for it. Every
/// frame of the stream goes through `whole`, in order.
public struct ChatAppends {
    /// The growing items' text so far, and the turn each belongs to.
    private var held: [String: (text: String, turn: String?)] = [:]
    private var epoch: String?
    public init() {}

    /// The frame with whole items; nil when an append doesn't start where the text held for its item ends: only a new
    /// stream, which sends whole items, recovers.
    public mutating func whole(_ f: LinkJSON) -> LinkJSON? {
        let page = ["snapshot", "reset"].contains(f["type"].string)
        guard page || f["type"].string == "batch" else { return f }
        let now = page ? f["page"]["epoch"].optString : f["batch"]["cursor"]["epoch"].optString
        if page || now != epoch { held = [:]; epoch = now }
        if page { f["page"]["items"].array.forEach { note($0) }; return f }
        var frame = f.object, batch = f["batch"].object, items: [Any] = []
        for id in f["batch"]["removedItemIds"].array { held[id.string] = nil }
        for j in f["batch"]["items"].array {
            var item = j.object
            if let append = item.removeValue(forKey: "textAppend") {
                let a = LinkJSON(append)
                guard let was = held[j["itemId"].string]?.text, Int64(was.utf16.count) == a["from"].int, let new = a["text"].raw as? String,
                      var block = j["body"]["blocks"].array.first?.object else { return nil }
                block["text"] = was + new
                var body = j["body"].object
                body["blocks"] = [block]
                item["body"] = body
            }
            items.append(item)
            note(LinkJSON(item))
        }
        batch["items"] = items
        frame["batch"] = batch
        for j in f["batch"]["items"].array where j["body"]["kind"].string == "turn" && j["body"]["state"].string != "running" {
            held = held.filter { $0.value.turn != j["itemId"].string }
        }
        return LinkJSON(frame)
    }

    /// Holds a reply or thought that may still grow: one text block, whole, not finished.
    private mutating func note(_ j: LinkJSON) {
        let b = j["body"], blocks = b["blocks"].array
        let grows = b["kind"].string == "message" && ["assistant", "reasoning"].contains(b["role"].string) && b["completedAt"].isNull
            && !j["shortened"].isTrue && blocks.count == 1 && blocks[0]["type"].string == "text"
        held[j["itemId"].string] = grows ? (blocks[0]["text"].string, j["turnScope"]["turnItemId"].optString) : nil
    }
}

/// One frame of `agentSession.subscribe`.
public enum ChatFrame: Equatable, Sendable {
    /// The first page (or, after `reset`, a fresh one): replace everything.
    case page(ChatPage)
    /// Items' current states and removals since the last frame; `queued`, `working` and `tasks` nil when unchanged.
    case batch(items: [ChatItem], removed: [String], fence: Int64?, queued: [ChatQueued]?, working: Bool?, tasks: ChatTasks? = nil)
    case end
    case other

    public init(_ f: LinkJSON) {
        switch f["type"].string {
        case "snapshot", "reset":
            var p = ChatPage(f["page"])
            if !f["fence"].isNull { p.fence = f["fence"].int }
            if let q = Self.queued(f) { p.queued = q }
            if let t = ChatTasks(frame: f) { p.tasks = t }
            self = .page(p)
        case "batch":
            let b = f["batch"]
            self = .batch(items: ChatItem.list(b), removed: b["removedItemIds"].array.compactMap(\.optString),
                          fence: f["fence"].isNull ? nil : f["fence"].int, queued: Self.queued(f), working: f["working"].optBool,
                          tasks: ChatTasks(frame: f))
        case "end": self = .end
        default: self = .other
        }
    }

    /// `queuedMessages`: absent keeps the list, null or `[]` empties it.
    static func queued(_ j: LinkJSON) -> [ChatQueued]? {
        guard j.object.keys.contains("queuedMessages") else { return nil }
        return j["queuedMessages"].array.map(ChatQueued.init)
    }
}

extension Array { var nilIfEmpty: Self? { isEmpty ? nil : self } }
