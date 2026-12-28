import AgentBoardCore
import Foundation

// The phone's Bots tab (docs/phone.md, "The Bots"): every bot of every computer, whatever the board's filters, profile
// and picked computer are. `--serve` only: the `bots` section of its `state` lines.

public struct BotsVM: Encodable {
    /// Orca's groups that have a bot here, in Orca's order.
    var groups: [BotGroupVM]
    /// The ones that need the person first, then by last activity.
    var bots: [BotRowVM]
}
public struct BotGroupVM: Encodable { var key: String; var name: String }

public struct BotRowVM: Encodable {
    var id: String
    var name: String
    var avatar: AvatarVM
    var host: String
    /// `needsYou`, `working`, `paused` or `idle`.
    var state: String
    var group: String?
    /// The start of the last thing it said in any of its chats, and how long ago it was last active.
    var line: String?
    var time: String
    /// Its computer is away: this is the last it said.
    var stale: String?
    /// What the row opens: the Home Chat, or the bot in Orca mobile when it has none.
    var home: BotChatVM
    var ask: BotAskVM?
    /// Its app on the phone (docs/bot-apps.md): a tap on the row opens it.
    var app: BotAppTabVM?
}
/// `id`, `chat` and `mobile` as on a card (`CardVM`).
public struct BotChatVM: Encodable { var id: String?; var chat: Bool?; var mobile: MobileVM? }
/// The latest of its chats that wait on the person; `more`: how many others do.
public struct BotAskVM: Encodable { var text: String; var time: String; var more: Int; var open: BotChatVM }

extension ViewModels {
    public static func bots(_ i: BoardInputs) -> BotsVM {
        let rows = (i.snapshot.workspaces.filter(\.isBot) + i.absentBots).map { w in (w: w, asks: w.staleSince == nil ? w.agents.filter(isWaiting) : []) }
            .map { (w: $0.w, asks: $0.asks, needs: !$0.asks.isEmpty || i.apps[$0.w.id].map { $0.count > 0 } ?? false) }
            .sorted { a, b in a.needs != b.needs ? a.needs : a.w.lastAt > b.w.lastAt }
        let used = Set(rows.compactMap(\.w.botGroup))
        return BotsVM(groups: i.snapshot.botGroups.filter { used.contains($0.id) }.map { BotGroupVM(key: $0.id, name: $0.name) },
                      bots: rows.map { botRow($0.w, asks: $0.asks, i) })
    }

    static func botRow(_ w: BoardWorkspace, asks: [BoardAgent], _ i: BoardInputs) -> BotRowVM {
        func chat(_ a: BoardAgent?) -> BotChatVM {
            BotChatVM(id: a?.id, chat: a.flatMap { i.mobileLinks && structuredSessionId($0) != nil && linked(w, i) ? true : nil }, mobile: mobile(w, a, i))
        }
        // The agents come newest first.
        let working = w.staleSince == nil && w.agents.contains { $0.state == .working }
        return BotRowVM(
            id: w.id, name: w.bot ?? w.name, avatar: avatar(w, i), host: w.host,
            state: !asks.isEmpty || i.apps[w.id].map { $0.count > 0 } ?? false ? "needsYou" : working ? "working" : w.botPaused ? "paused" : "idle", group: w.botGroup,
            line: w.agents.lazy.compactMap(\.last).first.map { pushShorten($0) }, time: ago(w.lastAt, now: i.now), stale: stale(w),
            home: chat(w.agents.first(where: \.home)),
            ask: asks.first.map { a in
                BotAskVM(text: pushShorten(a.last ?? a.prompt ?? a.title ?? ""), time: ago(a.updatedAt, now: i.now), more: asks.count - 1, open: chat(a))
            }, app: i.apps[w.id])
    }
}
