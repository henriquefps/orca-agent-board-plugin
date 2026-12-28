import AgentBoardCore
import AgentBoardLink
import Foundation

// The render-ready view models the engine sends (engine/docs/engine-protocol.md, "state"). Pure: everything comes
// from `BoardInputs`, every rule and every string from Core.

/// Everything the view models are built from.
public struct BoardInputs {
    public var snapshot = BoardSnapshot()
    public var prefs = BoardPrefs()
    public var view: ViewName = .list
    public var search = ""
    public var now: Int64 = 0
    public var loaded = false
    public var refreshing = false
    public var runs: [BoardRun] = []
    public var runsLoaded = false
    public var runsAt: Int64 = 0
    public var runsErrors: [String] = []
    public var showOlderRuns = false
    public var expandedRuns: Set<String> = []
    public var prs = PrCache()
    public var pendingTitles: [String: PendingTitle] = [:]
    public var links: [LinkStatus] = []
    public var busy: Set<String> = []
    public var notes: [String: Note] = [:]
    public var hiddenEnvironments: [String] = []
    public var cliResolved: String?
    public var userName = NSUserName()
    /// The reply fields (`ReplyController`): drafts, marks, the focused field, each field's text revision.
    public var replies: [String: ReplyDraft] = [:]
    public var replyMarks: [String: ReplyMark] = [:]
    public var replyFocus: ReplyFocus?
    public var replyRevs: [String: Int] = [:]
    public var orphans: [OrphanReply] = []
    /// Orca's suggested replies by session id.
    public var suggestions = SuggestionBook()
    /// "Close merged worktrees" (`CloseMergedController`): the uncommitted check, the confirmation and its run.
    public var closeDirty: [String: DirtyState] = [:]
    public var closeSheet: CloseSheetRequest?
    public var closeRun: ClosingRun?
    /// The file of an uploaded bot picture (`AvatarCache.file`), by its key.
    public var avatarFile: (String, Data) -> String? = { _, _ in nil }
    /// `--serve`: cards and workspaces carry `mobile`, what Orca mobile's link needs.
    public var mobileLinks = false
    /// `--serve`: the bots' apps by workspace id (`BotApps.tabs`).
    public var apps: [String: BotAppTabVM] = [:]
    /// And the bots with one that the board no longer has, their computer being away (`BotApps.absent`).
    public var absentBots: [BoardWorkspace] = []
    public init() {}

    public struct Note: Equatable, Sendable { public var text: String; public var tone: ToastTone
        public init(_ text: String, _ tone: ToastTone) { self.text = text; self.tone = tone } }

    var family: Family { AgentBoardCore.family(snapshot.workspaces) }
    var query: BoardQuery { prefs.query(view: view, search: search, now: now, in: snapshot) }
    var searching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }
    var closeRows: [CloseRow] { AgentBoardCore.closeRows(snapshot, status: { [prs] in prs.status($0) }, dirty: closeDirty) }
}

// MARK: Shapes

public struct StateMessage: Encodable {
    public var type = "state"
    public var full: Bool
    public var seq: Int
    public var header: HeaderVM?
    public var board: BoardVM?
    public var machines: MachinesVM?
    public var profiles: ProfilesVM?
    public var settings: SettingsVM?
    public var tray: TrayVM?
    public var close: CloseVM?
    /// `--serve` only: the phone's Bots tab.
    public var bots: BotsVM?
}

public struct ViewTitle: Encodable, Equatable { public var id: String; public var title: String }

public struct ChipVM: Encodable { var text: String; var tone: String; var picked: Bool; var tooltip: String }

public struct HeaderVM: Encodable {
    var views: [ViewTitle]
    var view: String
    var profile: ViewTitle
    var machines: ChipVM
    var searchPlaceholder: String
    var search: String
    var zoom: Int
}

public struct PillVM: Encodable {
    var key: String, label: String
    var count: Int?
    var text: String?
    var on: Bool
    var detail: String?, hint: String?
    var slashed: Bool
}

public struct PillsVM: Encodable { var status: [PillVM]; var scope: [PillVM] }
public struct CollapseVM: Encodable { var keys: [String]; var allCollapsed: Bool; var label: String }
public struct EmptyVM: Encodable { var kind: String; var text: String }
public struct ToggleVM: Encodable { var text: String; var on: Bool }
public struct MoreVM: Encodable { var text: String; var expanded: Bool }
public struct CountVM: Encodable { var status: String; var count: Int; var label: String }

public struct BoardVM: Encodable {
    var view: String
    var loaded: Bool
    var refreshing: Bool
    var updated: String
    var count: String
    var notices: [String]
    var errors: [String]
    var staleNote: String?
    var pills: PillsVM
    var recentPeriods: [Int]
    var collapseAll: CollapseVM?
    /// `filed`: "No profile" shows and nothing is left in none.
    var empty: EmptyVM?
    /// Under "No profile", what this view does not show (no chat, or the pills, the search or the machine hide it).
    var unshown: [CandidateVM]?
    var pinned: ItemVM?
    var items: [ItemVM]
    var stops: [String]
    var showOlder: ToggleVM?
    /// "Close 3 merged" above the cards (not in Runs), absent when nothing can be closed.
    var closeMerged: CloseButtonVM?
    /// Reply fields with text whose chat left the board.
    var orphans: [OrphanVM]
}

public struct CloseButtonVM: Encodable { var count: Int; var text: String; var tooltip: String }
public struct OrphanVM: Encodable { var id: String; var title: String; var text: String; var error: String? }

public enum ItemVM: Encodable {
    case card(CardVM), workspace(WorkspaceVM), group(GroupVM), bot(BotVM), run(RunVM)
    public func encode(to e: Encoder) throws {
        switch self {
        case .card(let v): try v.encode(to: e)
        case .workspace(let v): try v.encode(to: e)
        case .group(let v): try v.encode(to: e)
        case .bot(let v): try v.encode(to: e)
        case .run(let v): try v.encode(to: e)
        }
    }
}

public struct PrVM: Encodable { var number: Int; var url: String; var state: String; var ci: String; var review: String }
public struct ChildrenVM: Encodable { var count: Int, working: Int, waiting: Int, failed: Int, unread: Int }
/// `mascot`, `tile`, `rim`: the mascot's id, its tile's colour and whether it is dark. A mascot carries the initial too,
/// for an app without its picture.
public struct AvatarVM: Encodable { var kind: String; var path: String?; var text: String?; var color: Int?; var mascot: String?; var tile: String?; var rim: Bool? }
public struct ParentVM: Encodable { var before: String; var label: String; var after: String; var avatar: AvatarVM? }
public struct RenameVM: Encodable, Equatable { var available: Bool; var help: String }

public struct CardVM: Encodable {
    var kind = "card"
    var id: String
    var workspaceId: String
    var title: String
    var status: String
    var emphasis: String
    var statusLabel: String
    var strong: Bool
    var homeChat: Bool
    var forked: Bool
    var time: String?
    var message: String?
    var projectLine: String?
    /// The bot's picture before `projectLine` when the card's workspace is a bot's.
    var avatar: AvatarVM?
    var host: String?
    var prs: [PrVM]
    var showStatus: Bool
    /// The chat waits on a prompt (a question or a permission): offer "Answer in Orca", which opens it.
    var answerInOrca: Bool
    /// A chat that takes a typed reply: "Reply…" in the menu and Space.
    var canReply: Bool
    /// The quiet "Reply" button in the state row (a finished, unread chat).
    var replyButton: Bool
    /// Orca's suggested reply, the "↳" line (absent while a reply field is open or for chats blocked on a prompt).
    var suggestion: String?
    /// "Sent 14:32" / "Queued 14:32".
    var mark: MarkVM?
    /// The open reply field.
    var draft: DraftVM?
    var tail: String?
    var children: ChildrenVM?
    var parent: ParentVM?
    var fork: String?
    var stale: String?
    var agentKind: String
    var rename: RenameVM
    var canMarkRead: Bool
    var path: String?
    var sessionRef: String?
    /// The member key for "Profiles ›" (`profiles.toggleMember`).
    var profileKey: String
    /// In no profile while there is one: the mark that files it (here and on the other rows).
    var noProfile: Bool? = nil
    /// `--serve` only: where Orca mobile opens this agent.
    var mobile: MobileVM? = nil
    /// `--serve` only: a structured chat on a machine connected over OrcaLink, which the phone's own chat view opens.
    var chat: Bool? = nil
}

/// Orca mobile's `orca://h/<host id>/session/<worktreeId>?paneKey=…`: the machine (the board's label), Orca's
/// worktree id and the agent's pane key. The phone maps the machine to its own host id. `botId` (a bot's home): Orca
/// mobile's `orca://bot/<id>` finds the bot's computer by itself, with no host id.
public struct MobileVM: Encodable, Equatable { var machine: String; var worktreeId: String; var paneKey: String?; var botId: String? = nil }

public struct MarkVM: Encodable { var text: String; var queued: Bool; var tooltip: String }

public struct DraftVM: Encodable {
    var text: String
    /// Bumped when the engine replaced the text (a prefill, Tab, the text back after a refusal): take `text` then.
    var rev: Int
    var editable: Bool
    var sending: Bool
    var canSend: Bool
    /// The chat's suggestion as ghost text in the empty field (Tab takes it).
    var ghost: String?
    var queueNote: String?
    var outdated: String?
    var error: String?
    var send: String
    var hint: String
    var placeholder: String
    /// Take the keyboard focus when this changes; `selectAll`: select the text (a prefill).
    var focus: Int?
    var selectAll: Bool
}

public struct WorkspaceVM: Encodable {
    var kind = "workspace"
    var id: String
    var name: String
    var icon: String
    var unread: Bool
    var host: String
    var stale: String?
    var prs: [PrVM]
    var kanban: String?
    var pinned: Bool
    var time: String
    var depth: Int
    var foreignParent: String?
    var tooltip: String
    var empty: String?
    var canMarkRead: Bool
    /// "Close worktree…" in its menu: every PR merged, nothing uncommitted.
    var canClose: Bool
    var path: String?
    var profileKey: String
    var noProfile: Bool? = nil
    var cards: [CardVM]
    var mobile: MobileVM? = nil
    /// `--serve` only: "New chat" in its menu (its machine is connected over OrcaLink).
    var newChat: Bool? = nil
}

public struct GroupVM: Encodable {
    var kind = "group"
    var key: String
    var name: String
    var hosts: [String]
    var open: Bool
    var isBots: Bool
    var counts: [CountVM]
    var meta: String
    var noProfile: Bool? = nil
    var children: [ItemVM]
}

public struct BotVM: Encodable {
    var kind = "bot"
    var key: String
    var expandKey: String
    var workspaceId: String
    var name: String
    var avatar: AvatarVM
    var unread: Bool
    var host: String
    var stale: String?
    var open: Bool
    var counts: [CountVM]
    var time: String
    var tooltip: String
    var empty: String?
    var more: MoreVM?
    var canMarkRead: Bool
    var path: String?
    var profileKey: String
    var noProfile: Bool? = nil
    var cards: [CardVM]
}

public struct RunTaskVM: Encodable {
    var id: String
    var title: String
    var label: String
    var state: String
    var status: String
    var strong: Bool
    var muted: Bool
    var time: String
    var model: String?
    var note: String?
    var `where`: String?
    var host: String?
    var agentId: String?
    var workspaceId: String?
    var prs: [PrVM]
    var stale: String?
    var taskId: String
    var dispatchId: String?
    var sessionRef: String?
    var profileKey: String?
    var noProfile: Bool? = nil
}

public struct RunVM: Encodable {
    var kind = "run"
    var key: String
    var title: String
    var runId: String
    var hosts: [String]
    var open: Bool
    var time: String
    var counts: [CountVM]
    /// "2 to review": finished tasks whose pull request waits for the person (absent when none).
    var review: String?
    var coordinator: CardVM?
    /// "5 tasks", above the task cards (absent when the Run has none).
    var tasksLabel: String?
    var tasks: [RunTaskVM]
    var more: MoreVM?
    var empty: String?
}

public struct NoteVM: Encodable { var text: String; var tone: String }
public struct LinkVM: Encodable { var phase: String; var paired: Bool; var stateText: String; var busy: Bool; var note: NoteVM?; var canRename: Bool }
public struct HostVM: Encodable {
    var label: String
    var key: String?
    var isLocal: Bool
    var display: String
    var state: String
    var statusText: String
    var line: String
    var tooltip: String
    var via: String?
    var picked: Bool
    var link: LinkVM?
    var login: String?
    var defaultLogin: String?
}
public struct HiddenHostVM: Encodable { var name: String; var reason: String }
public struct MachinesVM: Encodable {
    var linked: String; var hosts: [HostVM]; var hidden: [HiddenHostVM]
    /// Which machines give suggested replies (Settings › Connection).
    var suggestions: String
}

public struct CloseRowVM: Encodable {
    var id: String
    var title: String
    var host: String
    var prs: String
    var eligible: Bool
    var blocker: String?
    /// `closed`, `skipped` or `failed` once the run reached it; `outcomeText` says why.
    var outcome: String?
    var outcomeText: String?
    var current: Bool
}

/// The "Close merged worktrees" confirmation. Always sent; `open` false when it is closed.
public struct CloseVM: Encodable {
    var open: Bool
    var single: Bool = false
    var title: String?
    var intro: String?
    var readyLabel: String?
    var blockedLabel: String?
    var ready: [CloseRowVM] = []
    var blocked: [CloseRowVM] = []
    var running: Bool = false
    var finished: Bool = false
    var progress: String?
    var summary: String?
}

public struct ProfileVM: Encodable { var id: String; var name: String; var members: [String] }
public struct CandidateVM: Encodable { var key: String; var name: String; var kind: String; var seen: Bool }
public struct ProfilesVM: Encodable { var active: String; var activeName: String; var list: [ProfileVM]; var candidates: [CandidateVM]
    /// How many projects and bots on the board are in no profile (0 with no profile saved): the picker's "No profile".
    var unfiled: Int
}

public struct SettingsValuesVM: Encodable {
    var defaultView: String, floatingChats: Bool, appearance: String, cliPath: String, bringOrcaToFront: Bool
    var showBotsBoard: Bool, switcherEnabled: Bool, notifyNeedsYou: Bool, zoom: Int, minWidth: Double, maxWidth: Double
    var hidden: [String]
    /// Recent's period in days (the pill turns Recent on or off; this only sets the period).
    var recentDays: Int
}
public struct ElementVM: Encodable { var id: String; var label: String; var shown: Bool }
public struct SettingsVM: Encodable {
    var values: SettingsValuesVM
    var cliResolved: String?
    var zoomSteps: [Int]
    var widthRange: [Double]
    var appearances: [ViewTitle]
    var elements: [ElementVM]
    var elementsTooltip: String
}

public struct TrayFirstVM: Encodable { var key: String; var agentId: String?; var workspaceId: String; var title: String; var subtitle: String }
public struct TrayVM: Encodable { var count: Int; var title: String; var tooltip: String; var header: String; var first: TrayFirstVM? }

public struct SwitcherEntryVM: Encodable {
    var key: String
    var kind: String
    var title: String
    var detail: String
    var host: String
    var time: String
    var status: String?
    var strong: Bool
    var section: String
    var sectionLabel: String
    var avatar: AvatarVM?
    var agentId: String?
    var workspaceId: String
    var sessionRef: String?
    /// Orca's suggested reply for the chat.
    var suggestion: String? = nil
}
public struct SwitcherVM: Encodable { var entries: [SwitcherEntryVM]; var empty: String? }

// MARK: Building

public enum ViewModels {
    static func projectName(_ snap: BoardSnapshot, _ w: BoardWorkspace) -> String {
        snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo
    }

    static func pr(_ p: BoardPr, _ cache: PrCache) -> PrVM {
        let s = cache.status(p)
        return PrVM(number: p.number, url: p.url, state: s?.state.rawValue ?? "unknown", ci: s?.ci.rawValue ?? "none", review: s?.review.rawValue ?? "none")
    }

    static func avatar(_ w: BoardWorkspace, _ i: BoardInputs) -> AvatarVM {
        let name = w.bot ?? w.name
        var initial = AvatarVM(kind: "initial", text: botInitial(name), color: avatarColorIndex(name, count: 6))
        switch w.avatar {
        case .image(let key, let png):
            if let p = i.avatarFile(key, png) { return AvatarVM(kind: "image", path: p) }
        case .emoji(let e): return AvatarVM(kind: "emoji", text: e)
        case .mascot(let id, let color, _):
            initial.kind = "mascot"; initial.mascot = id; initial.tile = color; initial.rim = isDarkTile(color) ? true : nil
        case .initial: break
        }
        return initial
    }

    static func stale(_ w: BoardWorkspace) -> String? { w.staleSince.map { staleTooltip(host: w.host, since: $0) } }

    public static func renameAvailability(_ a: BoardAgent, _ w: BoardWorkspace, _ links: [LinkStatus]) -> RenameAvailability {
        let st = links.first { $0.label == w.host }
        return AgentBoardCore.renameAvailability(a, w, linked: st?.source == .link, capable: st?.rename ?? false)
    }

    static func rename(_ a: BoardAgent, _ w: BoardWorkspace, _ i: BoardInputs) -> RenameVM {
        let r = renameAvailability(a, w, i.links)
        return RenameVM(available: r == .available, help: renameHelp(r))
    }

    static func noProfile(_ key: String, _ i: BoardInputs) -> Bool? { inNoProfile(key, i.prefs.profiles) ? true : nil }

    public static func card(_ a: BoardAgent, _ w: BoardWorkspace, grouped: Bool, _ i: BoardInputs, _ f: Family) -> CardVM {
        let snap = i.snapshot
        let m = cardModel(a, w, snap, f, hidden: i.prefs.hidden, grouped: grouped, title: i.pendingTitles[a.id]?.title ?? a.title, now: i.now)
        let parent = m.parent.map { r -> ParentVM in
            let parts = parentLineParts(r)
            return ParentVM(before: parts.before, label: parts.label, after: parts.after, avatar: r.parent.isBot ? avatar(r.parent, i) : nil)
        }
        let draft = i.replies[a.id]
        let mark = i.replyMarks[a.id].flatMap { $0.visible(now: i.now) ? $0 : nil }
        let action = draft == nil && mark == nil ? replyAffordance(a, w) : .none
        let current = i.suggestions.suggestion(for: a)
        return CardVM(
            id: a.id, workspaceId: w.id, title: m.title, status: m.status.rawValue, emphasis: cardEmphasis(f, a, w).rawValue,
            statusLabel: m.statusLabel, strong: m.strong, homeChat: m.homeChat, forked: m.forked, time: m.time, message: m.message,
            projectLine: m.projectLine, avatar: m.projectLine != nil && w.isBot ? avatar(w, i) : nil,
            host: m.showHost ? w.host : nil, prs: m.showPrs ? w.prs.map { pr($0, i.prs) } : [],
            showStatus: m.showStatus, answerInOrca: action == .answerInOrca,
            canReply: canReply(a), replyButton: action == .reply,
            suggestion: showsSuggestionLine(a, w, suggestion: current, replyOpen: draft != nil) ? current?.text : nil,
            mark: mark.map(markVM), draft: draft.map { draftVM($0, a, current, i) }, tail: m.tail,
            children: m.children.map { ChildrenVM(count: $0.count, working: $0.working, waiting: $0.waiting, failed: $0.failed, unread: $0.unread) },
            parent: parent, fork: m.fork.map { forkLineText($0, now: i.now) }, stale: stale(w), agentKind: a.kind.rawValue,
            rename: rename(a, w, i), canMarkRead: canMarkRead(a, w),
            path: canCopyPath(w) ? w.path : nil, sessionRef: orcaSessionRef(a), profileKey: profileMemberKey(w),
            noProfile: noProfile(profileMemberKey(w), i), mobile: mobile(w, a, i), chat: i.mobileLinks && structuredSessionId(a) != nil && linked(w, i) ? true : nil)
    }

    /// The workspace's machine is connected over OrcaLink now (the chat view needs it).
    static func linked(_ w: BoardWorkspace, _ i: BoardInputs) -> Bool {
        !w.floating && i.links.contains { $0.label == w.host && $0.phase == .connected }
    }

    static func mobile(_ w: BoardWorkspace, _ a: BoardAgent?, _ i: BoardInputs) -> MobileVM? {
        guard i.mobileLinks, !w.floating, !w.worktreeId.isEmpty else { return nil }
        return MobileVM(machine: w.host, worktreeId: w.worktreeId, paneKey: a?.paneKey, botId: w.botId)
    }

    static func markVM(_ m: ReplyMark) -> MarkVM {
        let t = clockTime(m.at)
        return MarkVM(text: m.queued ? L("Queued %@", t) : L("Sent %@", t), queued: m.queued,
                      tooltip: m.queued ? L("Orca queued the reply: it goes in when the chat's current turn or prompt is done.") : L("The chat took the reply."))
    }

    static func draftVM(_ d: ReplyDraft, _ a: BoardAgent, _ current: PromptSuggestion?, _ i: BoardInputs) -> DraftVM {
        let ghost = d.ghost(current)
        let focused = i.replyFocus?.id == a.id ? i.replyFocus : nil
        return DraftVM(
            text: d.text, rev: i.replyRevs[a.id] ?? 0, editable: d.editable, sending: d.sending, canSend: d.canSend, ghost: ghost,
            queueNote: replyQueuesBehindPrompt(a) ? L("This chat is waiting on a prompt in Orca: the message queues until the prompt is answered there.") : nil,
            outdated: d.outdated ? L("Outdated: the chat moved on after this suggestion. Edit the text or clear it to reply.") : nil,
            error: d.error, send: d.sending ? L("Sending…") : d.pendingRetry != nil ? L("Retry") : L("Send"),
            hint: ghost != nil ? L("⇥ accept · ↩ send · esc cancel") : L("↩ send · ⇧↩ new line · esc cancel"),
            placeholder: L("Reply to this chat…"), focus: focused?.token, selectAll: focused?.selectAll ?? false)
    }

    static func workspace(_ n: TreeNode, showProject: Bool, _ i: BoardInputs, _ f: Family) -> WorkspaceVM {
        let w = n.ws.ws
        return WorkspaceVM(
            id: w.id, name: (showProject ? "\(projectName(i.snapshot, w)) / " : "") + w.name,
            icon: w.isBot ? "bot" : w.isMain ? "main" : "branch", unread: w.unread, host: w.host, stale: stale(w),
            prs: w.prs.map { pr($0, i.prs) }, kanban: w.kanban == "in-progress" ? nil : w.kanban, pinned: w.pinned,
            time: ago(w.lastAt, now: i.now), depth: n.depth, foreignParent: n.foreignParent.map { L("child of %@", $0) },
            tooltip: stale(w) ?? L("Open workspace in Orca"), empty: n.ws.agents.isEmpty ? L("no open agent") : nil,
            canMarkRead: w.agents.first.map { canMarkRead($0, w) } ?? false,
            canClose: i.closeRows.first { $0.id == w.id }?.eligible == true, path: canCopyPath(w) ? w.path : nil,
            profileKey: profileMemberKey(w), noProfile: showProject && n.ws.agents.isEmpty ? noProfile(profileMemberKey(w), i) : nil,
            cards: n.ws.agents.map { card($0, w, grouped: true, i, f) }, mobile: mobile(w, nil, i),
            newChat: i.mobileLinks && linked(w, i) ? true : nil)
    }

    static func counts(_ c: StatusCounts) -> [CountVM] {
        c.shown.map { CountVM(status: $0.status.rawValue, count: $0.count, label: statusCountLabel($0.status, $0.count)) }
    }

    static func bot(_ n: TreeNode, _ i: BoardInputs, _ f: Family) -> BotVM {
        let w = n.ws.ws
        let key = botGroupKey(w), ek = botKey(w)
        let open = !i.prefs.closedGroups.contains(key)
        let expanded = i.prefs.expandedBots.contains(ek)
        let chats = botChats(f, n.ws, expanded: expanded, searching: i.searching)
        return BotVM(
            key: key, expandKey: ek, workspaceId: w.id, name: w.bot ?? w.name, avatar: avatar(w, i), unread: w.unread, host: w.host,
            stale: stale(w), open: open, counts: open ? [] : counts(statusCounts([n.ws])), time: ago(w.lastAt, now: i.now),
            tooltip: stale(w) ?? (open ? L("Hide this bot's chats") : L("Show this bot's chats")),
            empty: open && n.ws.agents.isEmpty ? L("no open agent") : nil,
            more: open && chats.hidden > 0 ? MoreVM(text: expanded ? L("Show less") : L("Show %d more", chats.hidden), expanded: expanded) : nil,
            canMarkRead: w.agents.first.map { canMarkRead($0, w) } ?? false, path: canCopyPath(w) ? w.path : nil,
            profileKey: profileMemberKey(w), noProfile: noProfile(profileMemberKey(w), i), cards: open ? chats.shown.map { card($0, w, grouped: true, i, f) } : [])
    }

    static func group(_ g: ProjectGroup, _ i: BoardInputs, _ f: Family) -> GroupVM {
        let open = !i.prefs.closedGroups.contains(g.key)
        let bots = g.key == BOTS_PROJECT
        return GroupVM(
            key: g.key, name: g.name, hosts: g.hosts, open: open, isBots: bots, counts: counts(g.statusCounts),
            meta: L("%d ws · %@", g.nodes.count, ago(g.lastAt, now: i.now)), noProfile: bots ? nil : noProfile(g.key, i),
            children: !open ? [] : g.nodes.map { bots ? .bot(bot($0, i, f)) : .workspace(workspace($0, showProject: false, i, f)) })
    }

    static func runCountLabel(_ s: CardStatus, _ n: Int) -> String {
        s == .waiting ? L("%d waiting (gate, question or a prompt)", n) : statusCountLabel(s, n)
    }

    static func runTask(_ it: RunItem, _ i: BoardInputs) -> RunTaskVM {
        let strong: Set<RunItemState> = [.needsYou, .gate, .question, .failed, .running, .review]
        var note: String?
        if let g = it.gate, !g.question.isEmpty { note = g.question }
        else if let q = it.question, !q.text.isEmpty { note = q.text }
        else if !i.prefs.hidden.contains(.reply) { note = it.agent?.last ?? it.task.subject }
        var place: String?
        if let w = it.ws { place = "\(projectName(i.snapshot, w)) / \(w.name)" }
        else if let d = it.dispatch, d.host != LOCAL_HOST || d.workspaceId != nil { place = L("workspace not on the board") }
        return RunTaskVM(
            id: it.id, title: it.title, label: it.label, state: it.state.rawValue, status: runItemStatus(it.state).rawValue,
            strong: strong.contains(it.state), muted: [.done, .queued, .blocked].contains(it.state), time: ago(it.at, now: i.now),
            model: agentModelLabel(it.dispatch, agent: it.agent), note: note, where: place, host: it.ws?.host ?? it.dispatch?.host,
            agentId: it.ws == nil ? nil : it.agent?.id, workspaceId: it.ws?.id, prs: (it.ws?.prs ?? []).map { pr($0, i.prs) },
            stale: it.ws.flatMap(stale), taskId: it.task.id, dispatchId: it.dispatch?.id, sessionRef: it.agent.flatMap(orcaSessionRef),
            profileKey: it.ws.map(profileMemberKey), noProfile: it.ws.flatMap { noProfile(profileMemberKey($0), i) })
    }

    static func run(_ g: RunGroup, _ i: BoardInputs, _ f: Family) -> RunVM {
        let open = !i.prefs.closedGroups.contains(g.key)
        let expanded = i.expandedRuns.contains(g.key)
        let shown = runShownItems(g, expanded: expanded, searching: i.searching)
        return RunVM(
            key: g.key, title: g.run.run.objective.isEmpty ? g.run.run.id : g.run.run.objective, runId: g.run.run.id, hosts: g.hosts,
            open: open, time: ago(g.lastAt, now: i.now),
            counts: g.counts.shown.map { CountVM(status: $0.status.rawValue, count: $0.count, label: runCountLabel($0.status, $0.count)) },
            review: g.counts.review > 0 ? L("%d to review", g.counts.review) : nil,
            coordinator: open ? g.coordinator.map { card($0.agent, $0.ws, grouped: false, i, f) } : nil,
            tasksLabel: g.items.isEmpty ? nil : L(g.items.count == 1 ? "%d task" : "%d tasks", g.items.count),
            tasks: open ? shown.shown.map { runTask($0, i) } : [],
            more: open && shown.hidden > 0 ? MoreVM(text: expanded ? L("Show less") : L("Show %d more", shown.hidden), expanded: expanded) : nil,
            empty: open && g.items.isEmpty && g.coordinator == nil ? L("No tasks yet.") : nil)
    }

    static func pills(_ row: PillRow) -> PillsVM {
        func one(_ p: PillSpec) -> PillVM {
            PillVM(key: p.key.rawValue, label: p.label, count: p.count, text: p.text, on: p.on, detail: p.detail, hint: p.hint, slashed: p.slashed)
        }
        return PillsVM(status: row.status.map(one), scope: row.scope.map(one))
    }

    public static func runsContentNow(_ i: BoardInputs, _ f: Family) -> RunsContent {
        runsContent(i.runs, i.snapshot, f, RunsQuery(i.query, showOlder: i.showOlderRuns), pr: { [prs = i.prs] in prs.status($0) })
    }

    public static func board(_ i: BoardInputs) -> BoardVM {
        let snap = i.snapshot, f = i.family, q = i.query, p = i.prefs
        let content = boardContent(snap, f, q, pinBots: p.showBotsBoard)
        let runs = i.view == .runs ? runsContentNow(i, f) : RunsContent()
        let rest = unshown(i, shownMembers(i.view, content, runs))
        let staleNote = staleCountNote(snap)
        let pillRow = boardPills(view: i.view, filters: p.filters, counts: filterCounts(snap, f, q), runs: runs.counts, staleNote: staleNote)
        if i.view == .runs {
            let keys = runs.groupKeys
            let showOlder: ToggleVM? = i.showOlderRuns ? ToggleVM(text: L("Hide older Runs"), on: true)
                : runs.older > 0 ? ToggleVM(text: L(runs.older == 1 ? "Show %d older Run" : "Show %d older Runs", runs.older), on: false) : nil
            let empty = p.activeProfile == NO_PROFILE && i.loaded ? nil
                : runsEmptyState(runs, snap, loaded: i.runsLoaded, profileName: p.activeProfileName, scope: p.profileScope,
                                 searching: i.searching, filters: p.filters, days: RunsQuery(q, showOlder: i.showOlderRuns).days)
            return BoardVM(
                view: i.view.rawValue, loaded: i.loaded, refreshing: i.refreshing,
                updated: runsUpdatedText(loaded: i.runsLoaded, at: i.runsAt, now: i.now),
                count: runsCountText(runs.groups.count, runs.groups.reduce(0) { $0 + $1.items.count }),
                notices: snap.notices, errors: snap.errors + i.runsErrors.map { L("Runs: %@", $0) }, staleNote: staleNote,
                pills: pills(pillRow), recentPeriods: RECENT_PERIODS,
                collapseAll: keys.isEmpty ? nil : collapse(keys, p.closedGroups), empty: empty.map(emptyVM) ?? rest.empty, unshown: rest.rows, pinned: nil,
                items: runs.groups.map { .run(run($0, i, f)) },
                stops: runStops(runs.groups, closed: p.closedGroups, expanded: i.expandedRuns, searching: i.searching).map(\.id),
                showOlder: showOlder, closeMerged: nil, orphans: orphans(i))
        }
        var items: [ItemVM] = []
        switch i.view {
        case .list: items = content.list.map { .card(card($0.agent, $0.ws.ws, grouped: false, i, f)) }
        case .tree: items = content.tree.map { .workspace(workspace($0, showProject: true, i, f)) }
        case .projects: items = content.projects.map { .group(group($0, i, f)) }
        case .runs: break
        }
        let keys = content.groupKeys
        return BoardVM(
            view: i.view.rawValue, loaded: i.loaded, refreshing: i.refreshing,
            updated: updatedText(loaded: i.loaded, refreshing: i.refreshing, at: snap.at, now: i.now),
            count: boardCountText(content), notices: snap.notices, errors: snap.errors, staleNote: staleNote,
            pills: pills(pillRow), recentPeriods: RECENT_PERIODS,
            collapseAll: i.view == .projects && !keys.isEmpty ? collapse(keys, p.closedGroups) : nil,
            empty: p.activeProfile == NO_PROFILE ? rest.empty
                : boardEmptyState(snap, content: content, loaded: i.loaded, profileName: p.activeProfileName, scope: p.profileScope).map(emptyVM),
            unshown: rest.rows,
            pinned: content.pinned.map { .group(group($0, i, f)) }, items: items,
            stops: boardStops(content, view: i.view, f: f, closed: p.closedGroups, expandedBots: p.expandedBots, searching: i.searching).map(\.id),
            showOlder: nil, closeMerged: closeButton(i), orphans: orphans(i))
    }

    /// The end of the board under "No profile", as on the Mac: every project and bot the picker counts can be filed there.
    static func unshown(_ i: BoardInputs, _ shown: Set<String>) -> (rows: [CandidateVM]?, empty: EmptyVM?) {
        guard i.loaded, i.prefs.activeProfile == NO_PROFILE else { return (nil, nil) }
        let loose = unfiled(i.snapshot, i.prefs.profiles), rest = loose.filter { !shown.contains($0.key) }
        return (rest.isEmpty ? nil : rest.map(candidate), loose.isEmpty ? EmptyVM(kind: "filed", text: L("Every project and bot is in a profile.")) : nil)
    }

    static func candidate(_ c: ProfileCandidate) -> CandidateVM {
        CandidateVM(key: c.key, name: c.name, kind: c.kind == .bot ? "bot" : "project", seen: c.seen)
    }

    static func orphans(_ i: BoardInputs) -> [OrphanVM] { i.orphans.map { OrphanVM(id: $0.id, title: $0.title, text: $0.text, error: $0.error) } }

    static func closeButton(_ i: BoardInputs) -> CloseButtonVM? {
        let n = i.closeRows.filter(\.eligible).count
        return n == 0 ? nil : CloseButtonVM(count: n, text: L("Close %d merged", n),
                                            tooltip: L("Close the worktrees whose pull requests are all merged and that have no uncommitted changes"))
    }

    public static func close(_ i: BoardInputs) -> CloseVM {
        guard let sheet = i.closeSheet else { return CloseVM(open: false) }
        let run = i.closeRun
        func row(_ r: CloseRow) -> CloseRowVM {
            var outcome: String?, text: String?
            switch run?.outcomes[r.id] {
            case .closed?: outcome = "closed"
            case .skipped(let why)?: outcome = "skipped"; text = L("Skipped: %@", why)
            case .failed(let why)?: outcome = "failed"; text = why
            case nil: break
            }
            return CloseRowVM(id: r.id, title: r.title(i.snapshot), host: r.ws.host, prs: r.prNumbers.map { "#\($0)" }.joined(separator: " "),
                              eligible: r.eligible, blocker: r.blocker, outcome: outcome, outcomeText: text, current: run?.current == r.id)
        }
        let ready = sheet.rows.filter(\.eligible), blocked = sheet.rows.filter { !$0.eligible }
        return CloseVM(
            open: true, single: sheet.single, title: sheet.single ? L("Close worktree") : L("Close merged worktrees"),
            intro: L("Every linked pull request is merged and there are no uncommitted changes. Closing runs orca worktree rm --force on the worktree's host; its local branch stays."),
            readyLabel: ready.isEmpty ? nil : L("Ready to close · %d", ready.count),
            blockedLabel: blocked.isEmpty ? nil : L("Can't verify · %d", blocked.count),
            ready: ready.map(row), blocked: blocked.map(row), running: run != nil && run?.finished != true, finished: run?.finished == true,
            progress: run.flatMap { $0.finished ? nil : $0.progressText(sheet.rows) }, summary: run.flatMap { $0.finished ? $0.summary : nil })
    }

    static func collapse(_ keys: [String], _ closed: Set<String>) -> CollapseVM {
        let all = allCollapsed(keys: keys, closed: closed)
        return CollapseVM(keys: keys, allCollapsed: all, label: all ? L("Expand all") : L("Collapse all"))
    }

    static func emptyVM(_ e: EmptyState) -> EmptyVM {
        switch e { case .plain(let t): EmptyVM(kind: "plain", text: t); case .profile(let t): EmptyVM(kind: "profile", text: t) }
    }

    /// Every machine the board reads, with health even before its first read.
    static func healths(_ snap: BoardSnapshot) -> [HostHealth] {
        snap.health + snap.hosts.filter { h in !snap.health.contains { $0.host == h } }.map(HostHealth.init(host:))
    }

    static func tone(_ t: MachinesChip.Tone) -> String {
        switch t { case .ok: "ok"; case .warning: "warning"; case .error: "error"; case .unknown: "unknown" }
    }

    public static func header(_ i: BoardInputs) -> HeaderVM {
        let snap = i.snapshot
        let chip = machinesChip(healths(snap), picked: i.prefs.host)
        var tip = snap.health.map { $0.tooltip(now: i.now) }.joined(separator: "\n\n")
        if !staleHosts(snap).isEmpty { tip += "\n\n" + L("Its cards show the last data seen, dimmed.") }
        return HeaderVM(
            views: ViewName.allCases.map { ViewTitle(id: $0.rawValue, title: $0.title) }, view: i.view.rawValue,
            profile: ViewTitle(id: i.prefs.activeProfile, title: i.prefs.activeProfileName ?? L("All")),
            machines: ChipVM(text: chip.text, tone: tone(chip.tone), picked: chip.picked, tooltip: tip),
            searchPlaceholder: i.view == .runs ? L("Search Runs, tasks, branches or PRs") : L("Search agents, projects or messages"),
            search: i.search, zoom: i.prefs.zoom)
    }

    static func phase(_ p: LinkPhase) -> String {
        switch p {
        case .unpaired: "unpaired"; case .connecting: "connecting"; case .connected: "connected"
        case .waiting: "waiting"; case .refused: "refused"; case .stopped: "stopped"
        }
    }

    static func toneName(_ t: ToastTone) -> String {
        switch t { case .info: "info"; case .success: "success"; case .warning: "warning"; case .danger: "danger" }
    }

    public static func machines(_ i: BoardInputs) -> MachinesVM {
        let snap = i.snapshot
        var labels = i.links.map(\.label)
        for h in snap.hosts where !labels.contains(h) { labels.append(h) }
        let hs = healths(snap)
        let hosts = labels.map { label -> HostVM in
            let st = i.links.first { $0.label == label }
            let h = hs.first { $0.host == label } ?? HostHealth(host: label)
            let local = label == LOCAL_HOST
            let state = h.statusText(now: i.now)
            let via = h.via.map { $0 == .link ? "OrcaLink" : "CLI" }
            let link = st.map { s in
                LinkVM(phase: phase(s.phase), paired: s.paired, stateText: s.stateText, busy: i.busy.contains(s.key),
                       note: i.notes[s.key].map { NoteVM(text: $0.text, tone: toneName($0.tone)) }, canRename: s.rename)
            }
            let login = st.flatMap { i.prefs.pairLogins[$0.key] }.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            return HostVM(
                label: label, key: st?.key, isLocal: local, display: local ? L("%@ (this computer)", label) : label,
                state: h.state.rawValue, statusText: state, line: ([label, state.isEmpty ? nil : state, via].compactMap { $0 }).joined(separator: " · "),
                tooltip: h.tooltip(now: i.now), via: h.via?.rawValue, picked: i.prefs.host == label, link: link,
                login: local ? nil : login, defaultLogin: local ? nil : st?.address.map { "\(i.userName)@\($0)" })
        }
        let linked = i.links.filter { $0.source == .link }.count
        return MachinesVM(
            linked: L("%d of %d machines on OrcaLink", linked, hosts.count), hosts: hosts,
            hidden: i.hiddenEnvironments.map { HiddenHostVM(name: $0, reason: L("Orca's SSH-managed runtime on another machine, not a machine of its own")) },
            suggestions: suggestionSupportText(i.links))
    }

    public static func profiles(_ i: BoardInputs) -> ProfilesVM {
        ProfilesVM(
            active: i.prefs.activeProfile, activeName: i.prefs.activeProfileName ?? L("All"),
            list: i.prefs.profiles.map { ProfileVM(id: $0.id, name: $0.name, members: $0.members) },
            candidates: profileCandidates(i.snapshot, i.prefs.profiles).map(candidate),
            unfiled: unfiled(i.snapshot, i.prefs.profiles).count)
    }

    public static func settings(_ i: BoardInputs) -> SettingsVM {
        let p = i.prefs
        return SettingsVM(
            values: SettingsValuesVM(
                defaultView: p.defaultView.rawValue, floatingChats: p.floatingChats, appearance: p.appearance.rawValue, cliPath: p.cliPath,
                bringOrcaToFront: p.bringOrcaToFront, showBotsBoard: p.showBotsBoard, switcherEnabled: p.switcherEnabled,
                notifyNeedsYou: p.notifyNeedsYou, zoom: p.zoom, minWidth: p.minWidth, maxWidth: p.maxWidth,
                hidden: p.hidden.map(\.rawValue).sorted(), recentDays: p.filters.recentDays),
            cliResolved: i.cliResolved, zoomSteps: Zoom.steps,
            widthRange: [BoardPrefs.widthRange.lowerBound, BoardPrefs.widthRange.upperBound],
            appearances: AppearanceChoice.allCases.map { ViewTitle(id: $0.rawValue, title: $0.title) },
            elements: CardElement.allCases.map { ElementVM(id: $0.rawValue, label: $0.label, shown: !p.hidden.contains($0)) },
            elementsTooltip: elementsTooltip(p.hidden))
    }

    /// "web-shop / checkout · Mac Mini" (a notification's subtitle, the tray's first agent).
    static func subtitle(_ snap: BoardSnapshot, _ w: BoardWorkspace) -> String {
        let project = w.floating ? L("Floating workspace") : projectName(snap, w)
        return (w.floating ? project : "\(project) / \(w.name)") + " · \(w.host)"
    }

    public static func tray(_ i: BoardInputs) -> TrayVM {
        let snap = i.snapshot, f = i.family
        let count = needsMeCount(snap)
        let entries = switcherEntries(snap, f, host: "", floating: i.prefs.floatingChats, query: "", recent: i.prefs.recentOpened)
        let first = firstNeedsYou(entries).map { e in
            TrayFirstVM(key: e.id, agentId: e.agent?.id, workspaceId: e.ws.id,
                        title: e.agent.map { i.pendingTitles[$0.id]?.title ?? $0.title ?? $0.prompt ?? L("(untitled)") } ?? e.project,
                        subtitle: subtitle(snap, e.ws))
        }
        return TrayVM(count: count, title: trayTitle(count), tooltip: trayTooltip(count, staleNote: staleCountNote(snap)),
                      header: trayMenuHeader(count), first: first)
    }

    public static func switcher(_ i: BoardInputs, query: String) -> SwitcherVM {
        let snap = i.snapshot, f = i.family
        let entries = switcherEntries(snap, f, host: i.prefs.host, floating: i.prefs.floatingChats, query: query, recent: i.prefs.recentOpened)
        let rows = entries.map { e -> SwitcherEntryVM in
            let w = e.ws
            let section = e.section == .needsYou ? "needsYou" : e.section == .recent ? "recent" : "rest"
            let sectionLabel = e.section == .needsYou ? L("Needs you") : e.section == .recent ? L("Recent") : L("Agents")
            let av = w.isBot ? avatar(w, i) : nil
            if let a = e.agent {
                let status = cardEmphasis(f, a, w)
                return SwitcherEntryVM(
                    key: e.id, kind: "agent", title: i.pendingTitles[a.id]?.title ?? a.title ?? a.prompt ?? L("(untitled)"),
                    detail: w.floating ? e.project : "\(e.project) / \(w.name)", host: w.host, time: ago(a.updatedAt, now: i.now),
                    status: status.rawValue, strong: status != .done, section: section, sectionLabel: sectionLabel, avatar: av,
                    agentId: a.id, workspaceId: w.id, sessionRef: orcaSessionRef(a), suggestion: i.suggestions.suggestion(for: a)?.text)
            }
            let project = e.kind == .project
            let branch = shortBranch(w.branch)
            return SwitcherEntryVM(
                key: e.id, kind: e.kind.rawValue, title: project ? e.project : w.name,
                detail: project ? [w.repo, branch].filter { !$0.isEmpty }.joined(separator: " · ")
                    : [e.project, branch == w.name ? "" : branch].filter { !$0.isEmpty }.joined(separator: " / "),
                host: w.host, time: project ? L("project") : L("workspace"), status: nil, strong: true, section: section,
                sectionLabel: sectionLabel, avatar: av, agentId: nil, workspaceId: w.id, sessionRef: nil)
        }
        return SwitcherVM(entries: rows, empty: rows.isEmpty ? switcherEmptyText(loaded: i.loaded, query: query) : nil)
    }
}
