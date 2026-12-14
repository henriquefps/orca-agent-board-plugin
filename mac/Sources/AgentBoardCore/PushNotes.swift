import Foundation

// Phone notifications (Web Push from the phone's board, docs/phone.md): which card changes notify, and their text.
// Pure: the engine sends them (linux/engine `Push.swift`), the crypto is AgentBoardLink's `WebPush`.

/// What a card's state notifies as.
public enum PushKind: String, Codable, CaseIterable, Sendable {
    /// A permission or question prompt (the card's own needs-you state).
    case needsYou
    /// A chat finished with an unread message.
    case finished
    case failed
}

/// What one phone wants notified (Settings › Notifications on the phone).
public struct PushPrefs: Codable, Equatable, Sendable {
    public var needsYou = true
    public var finished = false
    public var failed = true
    public init(needsYou: Bool = true, finished: Bool = false, failed: Bool = true) {
        self.needsYou = needsYou; self.finished = finished; self.failed = failed
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        needsYou = (try? c.decodeIfPresent(Bool.self, forKey: .needsYou)) ?? nil ?? true
        finished = (try? c.decodeIfPresent(Bool.self, forKey: .finished)) ?? nil ?? false
        failed = (try? c.decodeIfPresent(Bool.self, forKey: .failed)) ?? nil ?? true
    }
    public func wants(_ k: PushKind) -> Bool {
        switch k { case .needsYou: needsYou; case .finished: finished; case .failed: failed }
    }
}

/// The kind a card notifies as now, or nil (running, done and read, a terminal that finished).
public func pushKind(_ a: BoardAgent, _ w: BoardWorkspace) -> PushKind? {
    switch cardStatus(a, w).status {
    case .waiting: .needsYou
    case .failed: .failed
    case .unread: a.kind == .chat ? .finished : nil
    case .working, .done: nil
    }
}

/// One notification: `cardId` is the card's id (`BoardAgent.id`, what `#chat=<id>` opens) and its tag.
public struct PushNote: Equatable, Sendable {
    public var cardId: String
    public var kind: PushKind
    public var title: String
    public var body: String
    public init(cardId: String, kind: PushKind, title: String, body: String) {
        self.cardId = cardId; self.kind = kind; self.title = title; self.body = body
    }
}

/// Each card's last kind, remembered between snapshots. A card notifies when it enters a kind it was not in; the
/// first snapshot only sets the baseline (starting the engine never notifies). A card missing from a snapshot (a
/// machine that did not answer) keeps its kind, so it does not notify again when it comes back.
public struct PushWatch: Equatable, Sendable {
    public private(set) var known: [String: PushKind?]?
    public init() {}

    public mutating func update(_ snap: BoardSnapshot) -> [PushNote] {
        var next = known ?? [:]
        var out: [PushNote] = []
        for w in snap.workspaces {
            for a in w.agents {
                let k = pushKind(a, w)
                if let known, let k, known[a.id] != .some(k) { out.append(pushNote(a, w, k, snap)) }
                next[a.id] = .some(k)
            }
        }
        known = next
        return out
    }
}

/// Title: the card's title. Body: what happened and where (machine), then the question or last message, shortened.
public func pushNote(_ a: BoardAgent, _ w: BoardWorkspace, _ k: PushKind, _ snap: BoardSnapshot) -> PushNote {
    let what: String = switch k {
    case .needsYou: cardStatus(a, w).label
    case .failed: cardStatus(a, w).label
    case .finished: L("finished")
    }
    let project = w.floating ? L("Floating workspace") : snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo
    var body = "\(what) · \(project) · \(w.host)"
    if let m = (a.last ?? a.prompt).map { pushShorten($0) }, !m.isEmpty { body += "\n" + m }
    return PushNote(cardId: a.id, kind: k, title: pushShorten(a.title ?? a.prompt ?? L("(untitled)"), 80), body: body)
}

/// One line, at most `n` characters, with "…" when cut.
public func pushShorten(_ s: String, _ n: Int = 160) -> String {
    let one = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    return one.count <= n ? one : String(one.prefix(n - 1)).trimmingCharacters(in: .whitespaces) + "…"
}
