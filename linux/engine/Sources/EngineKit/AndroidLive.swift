import AgentBoardCore
import Foundation
import OrcaLink

// `--serve`: the Android app's live notification (docs/phone.md, "The Android app"): how many agents work and wait on the
// person, the conversation to open first and when the turn they started last began. A message goes out only when one of
// those changes, never at high priority, within a budget under Firebase's own; the phone runs the clock.

/// What the live notification shows; gone when nothing runs or waits.
struct AndroidLive: Equatable, Sendable {
    struct Top: Equatable, Sendable { var cardId: String; var title: String }
    var working = 0
    var waiting = 0
    var top: Top?
    /// When the turn the person started last began (ms), while it runs, and its chat's title.
    var since: Int64?
    var turn: String?

    var empty: Bool { working == 0 && waiting == 0 }

    /// Whether the phone needs a message to go from `o` to this: a new title alone is not worth one.
    func same(_ o: AndroidLive) -> Bool { working == o.working && waiting == o.waiting && top?.cardId == o.top?.cardId && since == o.since }

    /// `rows`: the Inbox's, in scope; `plan`: its order while the AI analysis is on; `turns`: when each running turn the
    /// person started began. Working counts every agent of the phone's profile; waiting, the chats this phone notifies about.
    static func now(_ snap: BoardSnapshot, rows: [InboxRow], plan: InboxPlan?, turns: [String: Int64], prefs: PushPrefs, profiles: [BoardProfile]) -> AndroidLive {
        typealias Waiting = (id: String, title: String, at: Int64)
        var wants = prefs
        wants.needsYou = true // the notifications may be off while this one is on
        func counts(_ id: String, _ g: PushGroup, _ member: String) -> Bool {
            wants.wants(PushNote(cardId: id, kind: .needsYou, title: "", body: "", group: g, member: member), profiles: profiles)
        }
        let scope = prefs.onlyProfile ? profileScope(profiles, active: prefs.profile) : nil
        let live = snap.workspaces.filter { $0.staleSince == nil }
        var out = AndroidLive()
        for w in live where scope?.contains(profileMemberKey(w)) ?? true {
            for a in w.agents where a.state == .working {
                out.working += 1
                if let t = turns[a.id], t > out.since ?? 0 { out.since = t; out.turn = title(a) }
            }
        }

        // The Inbox's Now, then the waiting chats it does not follow, then its Later; "No pending ask" waits on nobody.
        let waiting = rows.filter { r in
            r.archivedAt == nil && r.turns.first.map { $0.waiting && $0.answeredAt == nil } == true
                && counts(r.cardId, findAgent(id: r.cardId, in: snap).map { pushGroup($0.1) } ?? .topLevel, r.member)
        }
        func entry(_ r: InboxRow) -> Waiting { (r.cardId, r.title, r.turns[0].at) }
        var first: [Waiting] = waiting.map(entry), last: [Waiting] = []
        if let plan {
            let byKey = Dictionary(waiting.map { ($0.key, $0) }) { a, _ in a }, planned = Set(plan.order.map(\.row))
            func group(_ g: InboxGroup) -> [Waiting] { plan.order.filter { $0.group == g }.compactMap { byKey[$0.row].map(entry) } }
            first = waiting.filter { !planned.contains($0.key) }.map(entry).sorted { $0.at > $1.at } + group(.now)
            last = group(.later)
        }
        let known = Set((first + last).map(\.id))
        let cards: [Waiting] = live.flatMap { w in
            w.agents.filter { isWaiting($0) && !known.contains($0.id) && counts($0.id, pushGroup(w), profileMemberKey(w)) }.map { ($0.id, title($0), $0.updatedAt) }
        }.sorted { $0.at < $1.at }
        var all = first + cards + last
        if plan == nil { all.sort { $0.at < $1.at } }
        out.waiting = all.count
        out.top = all.first.map { Top(cardId: $0.id, title: $0.title) }
        return out
    }

    static func title(_ a: BoardAgent) -> String { a.title ?? a.prompt ?? L("(untitled)") }

    /// The `live` part of a message; empty: take the notification away.
    func fields(chat: (String) -> Bool) -> [String: Any] {
        guard !empty else { return [:] }
        var o: [String: Any] = ["working": working, "waiting": waiting]
        if let top { o["top"] = ["id": top.cardId, "title": pushShorten(top.title, 80), "chat": chat(top.cardId)] }
        if let since { o["since"] = since; o["turn"] = pushShorten(turn ?? "", 80) }
        return o
    }

    /// The running turn on a chat's newest page: when it began and whether the person began it (not another agent's
    /// mail, a Dispatch or an automation); nil when the page has no running turn.
    static func turn(_ page: ChatPage) -> (at: Int64, mine: Bool)? {
        guard let t = page.items.last(where: { $0.kind == "turn" && $0.state == "running" && !$0.sub }), let at = t.startedAt else { return nil }
        let opener = page.items.last { $0.kind == "message" && $0.role == "user" && !$0.sub && $0.seq <= t.seq }
        return (at, opener?.from == nil)
    }
}

/// How often one phone may get the live state. Firebase delays an app's collapsible messages to a phone past a burst of 20
/// and then one every 3 minutes (firebase.google.com/docs/cloud-messaging/throttling-and-quotas); this stays under it.
struct LiveBudget: Equatable, Sendable {
    static let burst = 15.0, refillMs = 180_000.0
    private var left = burst
    private var at: Int64 = 0

    /// 0 and one message taken, or how long (ms) until there is one.
    mutating func take(_ now: Int64) -> Int64 {
        left = min(Self.burst, left + Double(max(0, now - at)) / Self.refillMs)
        at = now
        guard left >= 1 else { return Int64(((1 - left) * Self.refillMs).rounded(.up)) }
        left -= 1
        return 0
    }
}
