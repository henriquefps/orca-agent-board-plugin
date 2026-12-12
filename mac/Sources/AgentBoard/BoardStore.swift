import SwiftUI
import Combine
import AppKit
import AgentBoardCore
import AgentBoardLink

typealias AgentBoardStatus = CardStatus

/// What the last reads learned, to skip slow calls (repo list, floating chats) on most polls.
/// Appends recorded frames to a file, one line each (`AGENTBOARD_SUGGESTION_RECORD`, debug only).
enum SuggestionRecorder {
    private static let lock = NSLock()
    static func json(_ v: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
    static func append(_ line: String, to path: String) {
        lock.withLock {
            if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
            guard let h = FileHandle(forWritingAtPath: path) else { return }
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        }
    }
}

final class ReadCache: @unchecked Sendable {
    var repos: [String: (at: Date, repos: [RepoRow])] = [:]
    var floating: (at: Date, ws: BoardWorkspace?)?
    /// `orca environment list`, reused for up to 60 s while OrcaLink serves the reads.
    var envs: (at: Date, json: JSON, error: String?)?
    /// Each host's last answer (good or failed), reused by refreshes that read only some hosts.
    var lastData: [String: CliHostData] = [:]
}

struct CloseSheetRequest: Identifiable {
    let id = UUID()
    var rows: [CloseRow]
    /// Opened from one workspace header.
    var single: Bool
}

/// One "Close" run: the confirmed ids in order, the one being removed, and what happened to each.
struct ClosingRun: Equatable {
    var ids: [String]
    var current: String?
    var outcomes: [String: CloseOutcome] = [:]
    var finished = false
    var summary: String {
        let v = outcomes.values
        return closeSummaryText(closed: v.filter { $0 == .closed }.count,
                                skipped: v.filter { if case .skipped = $0 { true } else { false } }.count,
                                failed: v.filter { if case .failed = $0 { true } else { false } }.count)
    }
}

struct ReplyFocus: Equatable { var id: String; var token: Int; var selectAll = false }

/// The title being edited on a card (Rename…).
struct RenameDraft: Equatable { var agentId: String; var text: String }

/// A new title shown on the card until the board's read has it (or 10 s pass).
struct PendingTitle: Equatable { var title: String; var until: Int64 }

struct Toast: Equatable, Identifiable { let id = UUID(); var text: String; var tone: Tone
    enum Tone { case info, success, warning, danger } }

@MainActor
final class BoardStore: ObservableObject {
    static let shared = BoardStore()
    let prefs = Prefs.shared

    @Published private(set) var snapshot = BoardSnapshot()
    @Published private(set) var fam = Family(byId: [:], kids: [:])
    @Published private(set) var loaded = false
    @Published private(set) var refreshing = false
    @Published private(set) var now = Int64(Date().timeIntervalSince1970 * 1000)
    @Published var toast: Toast?
    @Published var view: ViewName {
        didSet { if view == .runs && oldValue != .runs { Task { await refreshRuns() } } }
    }
    @Published var search = ""
    /// The last reveal reply, for the About line in Settings and for tests.
    @Published private(set) var lastReveal: String?
    /// The board's keyboard selection: a card or a Projects group header. Nil until a key or a click sets it.
    @Published var selection: NavStop?
    /// Bumped by ⌘F: the search field takes the focus.
    @Published var focusSearch = 0

    /// Pull request states from `gh` (open and draft ones refreshed at most every 60 s, merged and closed kept).
    @Published private(set) var prCache = PrCache()
    /// The uncommitted check of the close candidates, by workspace id, and when it ran.
    @Published private(set) var dirty: [String: DirtyState] = [:]
    private var dirtyAt: [String: Int64] = [:]
    /// The "Close merged worktrees" sheet, when open, and the run it started.
    @Published var closeSheet: CloseSheetRequest?
    @Published private(set) var closing: ClosingRun?

    /// Open reply fields by card agent id. The text lives here, so it survives scrolling, refreshes and failures.
    @Published var replies: [String: ReplyDraft] = [:]
    /// "Sent 14:32" / "Queued 14:32" after a reply, by card agent id.
    @Published private(set) var replyMarks: [String: ReplyMark] = [:]
    /// The reply field that takes the keyboard focus, and a counter that changes on every request.
    @Published private(set) var replyFocus: ReplyFocus?
    private var replyRunner: CliRunner?
    /// The chat title of each open reply field, for the banner that keeps a draft whose chat closed.
    private var replyTitles: [String: String] = [:]
    /// The send each card's `agent wait` follows (a newer send to the same chat takes over).
    private var replyFollowing: [String: String] = [:]

    /// Orca's suggested replies by session id (memory only), and the reader that keeps one chat stream per
    /// watched chat. See `syncSuggestions`.
    @Published private(set) var suggestions = SuggestionBook()
    private var suggestionReader: SuggestionReader?
    private var suggestionCount = -1
    private var suggestionPrefs: AnyCancellable?
    /// When the read that built the current snapshot began, ms since 1970.
    private var readStartedAt: Int64 = 0

    private var gh: GitHubClient?
    private var ghCheckedAt: Date?
    private var ghLogged = false
    private var prBusy = false
    private var dirtyBusy = false
    private var demoRemoved: Set<String> = []
    /// Demo data: titles renamed on the cards, by agent id.
    private var demoTitles: [String: String] = [:]

    /// The card whose title is being edited, and the text so far.
    @Published var renaming: RenameDraft?
    /// Titles just saved, shown until the board's read catches up, by agent id.
    @Published private(set) var pendingTitles: [String: PendingTitle] = [:]

    private let cache = ReadCache()
    /// One OrcaLink connection per paired host (OrcaLink first, the CLI as fallback, per host).
    let links = LinkManager()
    private var linkObserver: UUID?
    private var debouncer: Debouncer?
    /// Refreshes asked for while one ran: everything, or only these hosts.
    private var pendingFull = false
    private var pendingOnly: Set<String> = []
    var parityRunning = false
    /// Each host's health and last good answer (memory only).
    private var tracker = HealthTracker()
    private var staleCache = StaleCache()
    private var lastHosts: [CliHost] = []
    private var pollTask: Task<Void, Never>?
    private var clock: Timer?
    private let reveal = RevealClient()
    private var runner: CliRunner?
    private var toastTask: Task<Void, Never>?

    /// Orchestration Runs from every host (read only while the Runs view shows), when they were read, and what failed.
    @Published private(set) var runs: [BoardRun] = []
    @Published private(set) var runsLoaded = false
    @Published private(set) var runsAt: Int64 = 0
    @Published private(set) var runsErrors: [String] = []
    /// "Show older": the Runs view without its age limit, until the app quits.
    @Published var showOlderRuns = false { didSet { if showOlderRuns != oldValue { Task { await refreshRuns() } } } }
    /// Runs showing all their tasks ("Show N more"), by group key, until the app quits.
    @Published var expandedRuns: Set<String> = []
    private var runsBusy = false
    private var runsTask: Task<Void, Never>?
    private let runsCache = RunsCache()
    private var runsRunner: CliRunner?
    /// Each host's last Runs answer, kept while the host is away.
    private var runsLastGood: [String: RunsHostData] = [:]

    init() { view = Prefs.shared.defaultView }

    /// `AGENTBOARD_DEMO=1`: invented data instead of Orca's, for screenshots without anyone's real chats.
    static let demo = ProcessInfo.processInfo.environment["AGENTBOARD_DEMO"] == "1"

    /// `AGENTBOARD_ONLY=<text>`: only workspaces whose name or path contains the text, for checks on a throwaway
    /// worktree (the close sheet then can only ever list that one).
    static let only = ProcessInfo.processInfo.environment["AGENTBOARD_ONLY"].flatMap { $0.isEmpty ? nil : $0 }

    var needsMe: Int { needsMeCount(snapshot) }
    /// Some hosts' cards on the board are their last good answer, not live.
    var hasStale: Bool { !staleHosts(snapshot).isEmpty }
    /// `AGENTBOARD_FAKE_OFFLINE=<host>[,<host>]`: after the first good read, these hosts fail with a simulated connect
    /// error, for checking the offline handling without touching the network. Test only.
    static let fakeOffline = Set((ProcessInfo.processInfo.environment["AGENTBOARD_FAKE_OFFLINE"] ?? "")
        .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
    /// `AGENTBOARD_DEMO_HEALTH=online|offline|degraded` (demo data only): three hosts; `offline` takes Build server
    /// away for a few minutes, `degraded` makes Home server slow.
    static let demoHealth = ProcessInfo.processInfo.environment["AGENTBOARD_DEMO_HEALTH"]
    var query: BoardQuery { BoardQuery(view: view, host: prefs.host, q: search, filters: prefs.filters, now: now, profile: prefs.profileScope) }

    /// `AGENTBOARD_PARITY=1`: each cycle also builds the CLI snapshot of the hosts OrcaLink read and logs any field
    /// difference, redacted (`~/Library/Logs/Agent Board/parity.log`). A debug switch, off in normal use.
    static let parity = ProcessInfo.processInfo.environment["AGENTBOARD_PARITY"] == "1"

    func start() {
        guard pollTask == nil else { return }
        if !Self.demo { startLinks() }
        pollTask = Task { [weak self] in
            await self?.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(PollPolicy.tickSeconds))
                await self?.pollTick()
            }
        }
        runsTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(RUNS_REFRESH_SECONDS))
                if let self, self.runsVisible { await self.refreshRuns() }
            }
        }
        clock = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Int64(Date().timeIntervalSince1970 * 1000); self?.syncSuggestions() }
        }
        // The host picker and the filters change which chats are watched.
        suggestionPrefs = prefs.objectWillChange.debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.syncSuggestions() }
    }

    private var onlyDigest: String?
    /// When the last read of every host began.
    private var lastFullRead = Date.distantPast

    /// One poll tick (`PollPolicy`): hosts whose OrcaLink pushes changes only every 60 s (a safety net), the others
    /// every 15 s.
    private func pollTick() async {
        let pushed = Set(links.all.filter { $0.source == .link && $0.push }.map(\.label))
        switch PollPolicy.due(hosts: snapshot.hosts, pushed: pushed, sinceFull: Date().timeIntervalSince(lastFullRead)) {
        case nil: await refresh()
        case let only? where !only.isEmpty: await refresh(only: only)
        default: break
        }
    }

    /// Wires OrcaLink: status pushes and connection changes refresh that host, debounced (400 ms quiet, 1.5 s
    /// at most), so a burst of events is one read.
    private func startLinks() {
        debouncer = Debouncer(quietMs: 400, maxWaitMs: 1_500) { labels in
            await BoardStore.shared.refresh(only: labels)
        }
        linkObserver = links.observe { key, event in
            Task { @MainActor in BoardStore.shared.linkEvent(key, event) }
        }
        scheduleOutage()
        if ProcessInfo.processInfo.environment["AGENTBOARD_LINK_DEBUG"] == "1" { HostLink.debugSink = { BoardLog.note($0) } }
        if let path = ProcessInfo.processInfo.environment["AGENTBOARD_SUGGESTION_RECORD"], !path.isEmpty {
            // Debug: every chat-stream frame, redacted to its shape (no text), one JSON line each, for test fixtures.
            SuggestionReader.recordSink = { t, frame in
                let line = SuggestionRecorder.json(["at": Int64(Date().timeIntervalSince1970 * 1000), "host": t.host, "frame": frame] as [String: Any]) + "\n"
                SuggestionRecorder.append(line, to: path)
            }
        }
        if let path = ProcessInfo.processInfo.environment["AGENTBOARD_BOTS_RECORD"], !path.isEmpty {
            // Debug: each `bots.list` answer, redacted (no names, texts, ids or pictures), one JSON line each, for test fixtures.
            LinkRead.botsRecordSink = { frame in
                SuggestionRecorder.append(SuggestionRecorder.json(["frame": frame] as [String: Any]) + "\n", to: path)
            }
        }
    }

    private func linkEvent(_ key: String, _ event: HostLinkEvent) {
        ConnectionsModel.shared.reload()
        guard let label = links.status(key)?.label else { return }
        switch event {
        case .changed, .connected:
            if event == .changed, pushSince[label] == nil { pushSince[label] = Date() }
            debouncer?.signal(label)
        case .phase(let p):
            if p == .connected, let l = links.link(key) {
                Task {
                    let d = await l.lastDial, moved = await l.repinned
                    BoardLog.note("OrcaLink \(label) connected (Keychain \(d?.keychainMs ?? -1) ms, connect \(d?.connectMs ?? -1) ms)\(moved ? "; Keychain item re-created for team \(KeychainRepin.teamId ?? "?")" : "")")
                }
            } else {
                BoardLog.note("OrcaLink \(label) \(Self.phaseLog(p))")
            }
            // Lost or unpaired: read that host through the CLI now, so the strip and the cards follow at once.
            if p.isDown || p == .unpaired { debouncer?.signal(label) }
        }
    }

    /// First pushed change per host not yet on the board, for the latency line in the log.
    private var pushSince: [String: Date] = [:]

    static func phaseLog(_ p: LinkPhase) -> String {
        switch p {
        case .unpaired: return "unpaired (CLI)"
        case .connecting(let a): return "connecting (attempt \(a))"
        case .connected: return "connected"
        case .waiting(let a, let ms, let why): return "down: \(why); retry \(a) in \(ms) ms (CLI meanwhile)"
        case .refused(let why, _): return "refused: \(why) (CLI meanwhile)"
        case .stopped: return "stopped"
        }
    }

    /// `AGENTBOARD_LINK_OUTAGE=<host>:<after s>:<for s>` (test only): that host's OrcaLink drops after a while and
    /// cannot reconnect for a while (an endpoint nothing listens on), to check the CLI fallback and the return.
    private func scheduleOutage() {
        guard let spec = ProcessInfo.processInfo.environment["AGENTBOARD_LINK_OUTAGE"] else { return }
        let parts = spec.split(separator: ":").map(String.init)
        guard parts.count == 3, let after = Double(parts[1]), let length = Double(parts[2]) else { return }
        Task { [links] in
            try? await Task.sleep(for: .seconds(after))
            guard let key = links.status(label: parts[0])?.key, let l = links.link(key) else { return }
            BoardLog.note("simulated OrcaLink outage on \(parts[0]) for \(Int(length)) s")
            await l.simulateOutage(seconds: length)
        }
    }

    // MARK: Reading Orca

    /// Reads Orca: every host, or with `only` just those hosts (a pushed change), keeping the others' last answer.
    /// A refresh asked for while one runs is queued and runs right after.
    func refresh(only: Set<String>? = nil) async {
        if refreshing {
            if let only { pendingOnly.formUnion(only) } else { pendingFull = true }
            return
        }
        refreshing = true
        let started = Date()
        await read(only: only)
        refreshing = false
        logPushLatency(only ?? Set(snapshot.hosts), readStarted: started)
        if pendingFull {
            pendingFull = false; pendingOnly = []
            await refresh()
        } else if !pendingOnly.isEmpty {
            let next = pendingOnly
            pendingOnly = []
            await refresh(only: next)
        }
    }

    /// Only changes that arrived before the read started are on the board now.
    private func logPushLatency(_ hosts: Set<String>, readStarted: Date) {
        for h in hosts {
            guard let t = pushSince[h], t <= readStarted else { continue }
            pushSince[h] = nil
            BoardLog.note("pushed change on \(h) on the board \(Int(Date().timeIntervalSince(t) * 1000)) ms after the event")
        }
    }

    private func read(only: Set<String>?) async {
        let t0 = Date()
        if only == nil || !loaded { lastFullRead = t0 }
        let startedMs = Int64(t0.timeIntervalSince1970 * 1000)
        if Self.demo {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            var s = Self.demoHealth == nil ? demoSnapshot(now: nowMs) : demoHealthSnapshot(now: nowMs)
            s.workspaces.removeAll { demoRemoved.contains($0.id) }
            for i in s.workspaces.indices { for j in s.workspaces[i].agents.indices {
                if let t = demoTitles[s.workspaces[i].agents[j].id] { s.workspaces[i].agents[j].title = t }
            } }
            s.tookMs = 42
            apply(s); return
        }
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else {
            var s = BoardSnapshot(); s.notices = [NOTICE_NO_CLI]
            apply(s); return
        }
        let run = CliRunner(command: cmd)
        runner = run
        let fr = await Self.fetch(run, floating: prefs.floatingChats, cache: cache, fallback: lastHosts,
                                  offline: loaded ? Self.fakeOffline : [], links: links, only: loaded ? only : nil)
        if !fr.hosts.isEmpty { lastHosts = fr.hosts }
        var snap = buildSnapshot(fr, now: Int64(Date().timeIntervalSince1970 * 1000))
        if let only = Self.only {
            snap.workspaces.removeAll { !$0.name.contains(only) && !$0.path.contains(only) }
            // Checks on throwaway worktrees: when what they show changes, for measuring how fast changes land.
            let digest = snap.workspaces.map { w in "\(w.host)/\(w.name)[\(w.agents.map { "\($0.kind.rawValue):\($0.state.rawValue)" }.joined(separator: ","))]\(w.unread ? " unread" : "")\(w.kanban.map { " " + $0 } ?? "")\(w.prs.map { " pr#\($0.number)" }.joined())" }.sorted().joined(separator: " ")
            if digest != onlyDigest { onlyDigest = digest; BoardLog.note("only: \(digest.isEmpty ? "(none)" : digest)") }
        }
        snap.at = Int64(Date().timeIntervalSince1970 * 1000)
        snap.tookMs = Int(Date().timeIntervalSince(t0) * 1000)
        readStartedAt = startedMs
        apply(snap)
        if Self.parity, !fr.linkHosts.isEmpty, !parityRunning, let run = runner { runParity(run, fr) }
    }

    private static let renderTiming = ProcessInfo.processInfo.environment["AGENTBOARD_RENDER_TIMING"] == "1"

    private func apply(_ s: BoardSnapshot) {
        if Self.renderTiming { logRenderTime(cards: s.workspaces.reduce(0) { $0 + $1.agents.count }) }
        snapshot = s
        fam = family(s.workspaces)
        now = Int64(Date().timeIntervalSince1970 * 1000)
        if !pendingTitles.isEmpty {
            pendingTitles = pendingTitles.filter { id, p in
                p.until > now && fam.byId.values.contains { $0.agents.contains { $0.id == id && $0.title != p.title } }
            }
        }
        loaded = true
        if !prefs.host.isEmpty && !s.hosts.isEmpty && !s.hosts.contains(prefs.host) { prefs.host = "" }
        if !Self.demo, suggestions.dropWorking(s.workspaces, readStartedAt: readStartedAt) { suggestionsChanged() }
        syncSuggestions()
        Task { await refreshPullRequests() }
    }

    /// AGENTBOARD_RENDER_TIMING=1: how long the main thread takes from a new snapshot until the frame is committed
    /// (SwiftUI's update and layout, then Core Animation's commit), once per refresh.
    private func logRenderTime(cards: Int) {
        let t0 = CACurrentMediaTime(), zoom = prefs.zoom
        let obs = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, CFIndex.max) { o, _ in
            BoardLog.note(String(format: "render after refresh: %.1f ms (%d cards, zoom %d%%)", (CACurrentMediaTime() - t0) * 1000, cards, zoom))
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), o, .commonModes)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), obs, .commonModes)
    }

    // MARK: Pull requests and the uncommitted check

    func prStatus(_ pr: BoardPr) -> PrStatus? { prCache.status(pr) }
    /// No PR read or uncommitted check running (for the self-tests).
    var prIdle: Bool { !prBusy && !dirtyBusy }

    /// Rows for the close sheet: eligible worktrees and the ones that can't be verified.
    var closeRowsNow: [CloseRow] { closeRows(snapshot, status: { [prCache] in prCache.status($0) }, dirty: dirty) }
    var closableCount: Int { closeRowsNow.filter(\.eligible).count }
    func closeRow(_ w: BoardWorkspace) -> CloseRow? { closeRowsNow.first { $0.id == w.id } }

    /// Asks `gh` for the PRs that are due (never more than once a minute each, merged and closed ones once), then
    /// checks the close candidates for uncommitted changes. Runs beside the agent polling and never holds it up:
    /// without `gh`, or signed out, it logs once and shows nothing.
    func refreshPullRequests() async {
        if Self.demo {
            prCache = demoPrStatuses()
            dirty = demoDirtyStates(snapshot)
            return
        }
        if prBusy { return }
        prBusy = true
        defer { prBusy = false }
        if gh == nil || ghCheckedAt.map({ Date().timeIntervalSince($0) > 600 }) == true {
            ghCheckedAt = Date()
            let client = GitHubClient()
            let why = await Task.detached { client.unavailableReason() }.value
            if let why {
                gh = nil
                if !ghLogged { ghLogged = true; NSLog("agent-board: pull request status off: %@", why) }
                return
            }
            gh = client
        }
        guard let gh else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let due = prCache.due(prRefs(snapshot.workspaces), now: now)
        if !due.isEmpty {
            let answers: [(String, String, [Int], [Int: PrStatus]?)] = await withTaskGroup(of: (String, String, [Int], [Int: PrStatus]?).self) { group in
                var out: [(String, String, [Int], [Int: PrStatus]?)] = []
                var started = 0
                for d in due {
                    if started >= 4, let r = await group.next() { out.append(r) }
                    group.addTask { (d.owner, d.name, d.numbers, gh.fetch(owner: d.owner, name: d.name, numbers: d.numbers)) }
                    started += 1
                }
                for await r in group { out.append(r) }
                return out
            }
            var c = prCache
            for (owner, name, asked, answer) in answers { c.store(owner: owner, name: name, asked: asked, answer: answer ?? [:], at: now) }
            prCache = c
        }
        await refreshDirty()
    }

    /// Runs the uncommitted check for close candidates not checked in the last minute (or `only`, now).
    func refreshDirty(only: [String]? = nil) async {
        if Self.demo { dirty = demoDirtyStates(snapshot); return }
        if dirtyBusy && only == nil { return }
        dirtyBusy = true
        defer { dirtyBusy = false }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let cands = snapshot.workspaces.filter { w in
            if let only { return only.contains(w.id) }
            return isCloseCandidate(w, status: { [prCache] in prCache.status($0) }) && now - (dirtyAt[w.id] ?? 0) >= 60_000
        }
        if cands.isEmpty { return }
        let result = await Task.detached { DirtyChecker().check(cands) }.value
        for (id, st) in result { dirty[id] = st; dirtyAt[id] = now }
    }

    // MARK: Closing merged worktrees

    /// Opens the confirmation sheet: every row, or only `only` (a header's "Close worktree…"). The candidates are
    /// checked again first, so the sheet never offers a worktree on an old answer.
    func openCloseSheet(only: String? = nil) async {
        let ids = closeRowsNow.map(\.id).filter { only == nil || $0 == only }
        await refreshDirty(only: ids)
        let rows = closeRowsNow.filter { only == nil || $0.id == only }
        guard !rows.isEmpty else { say(L("No merged worktree to close."), .info); return }
        closing = nil
        closeSheet = CloseSheetRequest(rows: rows, single: only != nil)
    }

    /// Removes the confirmed worktrees, one at a time. Before any removal it reads Orca and runs the uncommitted
    /// check again, and removes only confirmed ids that are still eligible; nothing outside `ids` is ever touched.
    func closeConfirmed(_ ids: [String]) async {
        guard closing == nil || closing?.finished == true, !ids.isEmpty else { return }
        var run = ClosingRun(ids: ids)
        closing = run
        if !Self.demo { await refresh() }
        await refreshDirty(only: ids)
        let check = recheck(confirmed: ids, snapshot, status: { [prCache] in prCache.status($0) }, dirty: dirty)
        for (id, why) in check.skipped { run.outcomes[id] = .skipped(why) }
        closing = run
        for w in check.go {
            run.current = w.id
            closing = run
            if Self.demo {
                try? await Task.sleep(for: .milliseconds(700))
                demoRemoved.insert(w.id)
                run.outcomes[w.id] = .closed
            } else if let args = removeArgs(w), let cli = runner {
                let r = await cli.run(args, timeout: 180)
                run.outcomes[w.id] = r.error.map { .failed($0) } ?? .closed
            } else {
                run.outcomes[w.id] = .failed(L("Orca CLI not found"))
            }
            if run.outcomes[w.id] == .closed { dirty[w.id] = nil; dirtyAt[w.id] = nil }
            closing = run
        }
        run.current = nil
        run.finished = true
        closing = run
        let n = run.outcomes.values.filter { $0 == .closed }.count
        say(run.summary, n == ids.count ? .success : .warning)
        await refresh()
    }

    /// What one poll learned: each host's answer, its fetch record, and the floating workspace.
    struct HostRead {
        var hosts: [CliHost] = []
        var data: [CliHostData] = []
        var fetches: [HostFetch] = []
        var endpoints: [String: String] = [:]
        var extra: BoardWorkspace?
        var envError: String?
        /// Hosts OrcaLink read this time.
        var linkHosts: [String] = []
    }

    /// Records the fetches, swaps in the last good answer of each failed host (stale), and builds the snapshot.
    private func buildSnapshot(_ fr: HostRead, now: Int64) -> BoardSnapshot {
        for f in fr.fetches { tracker.record(f, endpoint: fr.endpoints[f.host]) }
        let merged = mergeStale(fr.data, tracker: tracker, cache: &staleCache, now: now)
        var snap = snapshotFromCli(merged, extra: fr.extra.map { [$0] } ?? [])
        // The strip says which host is away; the banner would only repeat it.
        snap.errors = []
        snap.health = tracker.ordered(snap.hosts)
        if let e = fr.envError, fr.hosts.count == 1 { snap.notices.append(L("Could not list paired servers: %@", e)) }
        return snap
    }

    /// The demo's three hosts with a scripted outage or slow host, through the same tracker and stale merge.
    private func demoHealthSnapshot(now: Int64) -> BoardSnapshot {
        let scenario = Self.demoHealth ?? "online"
        let fresh = demoHostData(now: now, third: true)
        let away = scenario == "offline" ? "Build server" : nil
        if tracker.hosts.isEmpty {
            // Before the outage: every host answered 6 minutes ago, so the cache holds their data.
            let then = now - 6 * 60_000
            for d in fresh { tracker.record(HostFetch(host: d.host.label, at: then, durationMs: 350)) }
            _ = mergeStale(fresh, tracker: tracker, cache: &staleCache, now: then)
            if let away { tracker.record(HostFetch(host: away, at: now - 4 * 60_000, durationMs: 30_000, error: "connect ECONNREFUSED")) }
        }
        var data = fresh
        var fetches: [HostFetch] = []
        for i in data.indices {
            let h = data[i].host.label
            if h == away {
                data[i] = CliHostData(host: data[i].host, repos: data[i].repos, error: "connect ECONNREFUSED")
                fetches.append(HostFetch(host: h, at: now, durationMs: 30_000, error: "connect ECONNREFUSED"))
            } else {
                fetches.append(HostFetch(host: h, at: now, durationMs: scenario == "degraded" && h == "Home server" ? 12_400 : 350,
                                         via: h == "Home server" ? .cli : .link))
            }
        }
        let fr = HostRead(hosts: data.map(\.host), data: data, fetches: fetches,
                          endpoints: ["Build server": "WebSocket", "Home server": "WebSocket", LOCAL_HOST: L("this Mac")])
        var s = buildSnapshot(fr, now: now)
        s.at = now
        return s
    }

    /// One host through the CLI: `repo list` (cached 60 s) and `worktree ps`, as before 0.8.0.
    nonisolated static func cliRead(_ run: CliRunner, _ h: CliHost, cached: (at: Date, repos: [RepoRow])?, freshRepos: Bool = false)
        async -> (data: CliHostData, fresh: [RepoRow]?, partial: String?) {
        var repos = cached?.repos ?? []
        var fresh: [RepoRow]?
        var partial: String?
        if !freshRepos, let c = cached, Date().timeIntervalSince(c.at) < 60 {} else {
            let r = await run.run(["repo", "list", "--environment", h.env])
            if let j = r.json { repos = reposFromCli(host: h.label, j); fresh = repos } else { partial = r.error ?? "repo list: no answer" }
        }
        let ps = await run.run(["worktree", "ps", "--limit", "10000", "--environment", h.env])
        let data = ps.json != nil ? CliHostData(host: h, ps: ps.json, repos: repos) : CliHostData(host: h, repos: repos, error: ps.error ?? "no answer")
        return (data, fresh, partial)
    }

    /// The floating workspace through the CLI: chat ids from Orca's session store, then `orca agent show` each.
    nonisolated static func cliFloating(_ run: CliRunner) async -> BoardWorkspace? {
        guard let ids = await Task.detached(operation: { FloatingStore.read() }).value, !ids.isEmpty else { return nil }
        var shows: [JSON] = []
        for id in ids { if let j = await run.run(["agent", "show", id], timeout: 10).json { shows.append(j) } }
        return floatingWorkspace(shows)
    }

    nonisolated static func fetch(_ run: CliRunner, floating: Bool, cache: ReadCache, fallback: [CliHost], offline: Set<String>,
                                  links: LinkReading? = nil, only: Set<String>? = nil) async -> HostRead {
        // The host list. While OrcaLink serves reads it is reused for up to 60 s, so a pushed change never waits
        // for a CLI process; without OrcaLink it is read every cycle, as before.
        let linkUp = links?.anyConnected ?? false
        let envJSON: JSON, envError: String?
        if let c = cache.envs, only != nil || linkUp, Date().timeIntervalSince(c.at) < 60 {
            envJSON = c.json; envError = c.error
        } else {
            let envs = await run.run(["environment", "list"])
            envJSON = envs.json ?? .null; envError = envs.error
            cache.envs = (Date(), envJSON, envError)
            // A failed list would drop the paired servers' links: keep them until the list answers again.
            if envs.error == nil { links?.sync(LinkTarget.targets(envJSON)) }
        }
        var hosts = hostsFromEnvironments(envJSON)
        // The list itself failed: keep asking the hosts known so far, so none of them vanishes.
        if envError != nil, hosts.count == 1, fallback.count > 1 { hosts = fallback }
        var endpoints: [String: String] = [LOCAL_HOST: L("this Mac")]
        for e in envJSON["environments"].array { if let n = endpointNameOf(environment: e) { endpoints[e["name"].string] = n } }
        let cached = cache.repos
        let last = cache.lastData
        typealias Row = (Int, CliHostData, [RepoRow]?, HostFetch?)
        let results: [(CliHostData, [RepoRow]?, HostFetch?)] = await withTaskGroup(of: Row.self) { group in
            for (i, h) in hosts.enumerated() {
                group.addTask {
                    // Not asked this time: the last answer stands (and the health strip keeps its record).
                    if let only, !only.contains(h.label), let prev = last[h.label] { return (i, prev, nil, nil) }
                    let t0 = Date()
                    func ms() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
                    func stamp() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
                    if offline.contains(h.label) {
                        let why = "connect ECONNREFUSED (simulated by AGENTBOARD_FAKE_OFFLINE)"
                        return (i, CliHostData(host: h, repos: cached[h.env]?.repos ?? [], error: why), nil,
                                HostFetch(host: h.label, at: stamp(), durationMs: 0, error: why))
                    }
                    var linkDown = false
                    var linkReason: String?
                    if let links {
                        let r = await links.read(label: h.label)
                        if var d = r.data {
                            d.host = h
                            return (i, d, d.repos, HostFetch(host: h.label, at: stamp(), durationMs: ms(), via: .link))
                        }
                        linkDown = linkDownForHealth(r.source)
                        linkReason = r.error ?? links.downReason(label: h.label)
                    }
                    let c = await cliRead(run, h, cached: cached[h.env])
                    let fetch = HostFetch(host: h.label, at: stamp(), durationMs: ms(), error: c.data.error,
                                          partialError: c.data.error == nil ? c.partial : nil, via: .cli, linkDown: linkDown, linkReason: linkReason)
                    return (i, c.data, c.fresh, fetch)
                }
            }
            var out: [Row] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2, $0.3) }
        }
        for (d, fresh, fetch) in results {
            if fetch != nil, let fresh { cache.repos[d.host.env] = (Date(), fresh) }
            cache.lastData[d.host.label] = d
        }

        var extra: BoardWorkspace?
        if floating {
            if let only, !only.contains(LOCAL_HOST) {
                extra = cache.floating?.ws
            } else {
                let viaLink: (ok: Bool, ws: BoardWorkspace?) = await links?.floating() ?? (false, nil)
                if viaLink.ok {
                    extra = viaLink.ws
                    cache.floating = (Date(), extra)
                } else if let c = cache.floating, Date().timeIntervalSince(c.at) < 20 {
                    extra = c.ws
                } else {
                    extra = await cliFloating(run)
                    cache.floating = (Date(), extra)
                }
            }
        }
        let linkHosts = results.compactMap { $0.2?.via == .link ? $0.2?.host : nil }
        return HostRead(hosts: hosts, data: results.map(\.0), fetches: results.compactMap(\.2), endpoints: endpoints, extra: extra,
                        envError: envError, linkHosts: linkHosts)
    }

    // MARK: Orchestration Runs

    /// The Runs view is on screen: the only time the Runs are read.
    var runsVisible: Bool {
        guard view == .runs, let w = WindowHub.shared.window else { return false }
        return w.isVisible && !w.isMiniaturized && w.occlusionState.contains(.visible)
    }

    var runsQuery: RunsQuery { RunsQuery(query, showOlder: showOlderRuns) }
    /// What the Runs view draws now.
    var runsContentNow: RunsContent { runsContent(runs, snapshot, fam, runsQuery, pr: { [prCache] in prCache.status($0) }) }

    /// Reads every host's Runs (see `RunsReader`), read-only, at most one read at a time.
    func refreshRuns() async {
        if runsBusy { return }
        runsBusy = true
        defer { runsBusy = false }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if Self.demo {
            runs = mergeRuns(demoRuns(now: now))
            runsAt = now; runsLoaded = true; runsErrors = []
            return
        }
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else { runsLoaded = true; return }
        // The paired hosts come from the board's first read: wait for it (the Runs view may be the one shown at launch).
        for _ in 0..<150 where !loaded { try? await Task.sleep(for: .milliseconds(200)) }
        if runsRunner == nil { runsRunner = CliRunner(command: cmd, limit: 3) }
        guard let run = runsRunner else { return }
        var hosts = lastHosts.isEmpty ? [CliHost(env: "local", label: LOCAL_HOST)] : lastHosts
        if let h = Self.onlyRunsHost { hosts = hosts.filter { $0.label == h || $0.env == h } }
        // A host the health strip has as offline is not asked (it would only time out): its last Runs stay.
        let away = Set(hosts.map(\.label).filter { tracker.health($0).state == .offline })
        let days: Int? = showOlderRuns ? nil : runsQuery.days
        let t0 = Date()
        let fresh = await RunsReader.read(run, hosts: hosts.filter { !away.contains($0.label) }, now: now, days: days, cache: runsCache)
        var data: [RunsHostData] = []
        for h in hosts {
            if let d = fresh.first(where: { $0.host.label == h.label }), d.error == nil { runsLastGood[h.label] = d; data.append(d) }
            else if let old = runsLastGood[h.label] { data.append(old) }
        }
        runs = mergeRuns(data)
        runsErrors = fresh.compactMap { d in d.error.map { "\(d.host.label): \($0)" } }
        runsAt = Int64(Date().timeIntervalSince1970 * 1000)
        runsLoaded = true
        NSLog("agent-board: runs read in %d ms (%d Runs)", Int(Date().timeIntervalSince(t0) * 1000), runs.count)
    }

    /// The refresh button and ⌘R: the agents, and the Runs too while their view shows.
    func refreshNow() async {
        await refresh()
        if view == .runs { await refreshRuns() }
    }

    /// `AGENTBOARD_RUNS_HOST=<label>`: read Runs from one host only (for checks).
    static let onlyRunsHost = ProcessInfo.processInfo.environment["AGENTBOARD_RUNS_HOST"].flatMap { $0.isEmpty ? nil : $0 }

    /// Opens a Run item's worker chat in Orca (its workspace when the chat is not on the board).
    func open(_ item: RunItem) async {
        if let w = item.ws { await open(item.agent, in: w); return }
        say(L("This worker's workspace is not on the board (it may have been closed)."), .info)
    }

    // MARK: Opening an agent in this Mac's Orca window

    /// Opens the agent (or the workspace's newest agent) in this Mac's Orca window. `bringToFront` overrides the
    /// setting (the switcher's ⌘Enter). Returns whether Orca opened it; the toast says what happened either way.
    /// The switcher's Recent list remembers `remember` (by default the agent, or the workspace without one).
    @discardableResult
    func open(_ a: BoardAgent?, in w: BoardWorkspace, bringToFront: Bool? = nil, remember: String? = nil) async -> Bool {
        let front = bringToFront ?? prefs.bringOrcaToFront
        prefs.rememberOpen(remember ?? a.map { recentKey(agent: $0.id) } ?? recentKey(workspace: w.id))
        if Self.demo { say(L("Demo data: nothing to open in Orca"), .info); return false }
        if let req = chatTabRequest(workspace: w, agent: a) { return await openChat(req, in: w, front: front) }
        if let target = revealTarget(workspace: w, agent: a) {
            let out = await reveal.reveal(target)
            lastReveal = out.summary
            if out.ok {
                say(L("Opened in Orca: %@", w.floating ? L("floating workspace") : "\(w.repo)/\(w.name)"), .success)
                if front { Self.activateOrca() }
                return true
            }
            if w.env == "local", w.selector != nil, await activateLocal(w, front: front) { return true }
            say(L("Could not open %@ agent in this window: %@", w.host, out.summary), .danger)
            return false
        }
        if w.env == "local", w.selector != nil, await activateLocal(w, front: front) { return true }
        // No agent to reveal (a paired server's workspace, or `worktree activate` failed): switch to the workspace.
        if let target = workspaceFocusTarget(w) {
            let out = await reveal.reveal(target)
            lastReveal = out.summary
            if out.ok {
                say(L("Opened in Orca: %@", "\(w.repo)/\(w.name)"), .success)
                if front { Self.activateOrca() }
                return true
            }
        }
        say(L("Orca could not open this workspace."), .warning)
        return false
    }

    /// A chat: selects its tab (`session.tabs.activate`) and switches this Mac's window to its workspace. A paired
    /// server's chat is selected first (this Mac's window keeps that selection until it shows the workspace, so there is
    /// no flash of another tab); this Mac's own chat after the switch (its window only follows while on the workspace).
    /// The toast says "Opened" only when the tab was selected.
    private func openChat(_ req: ChatTabRequest, in w: BoardWorkspace, front: Bool) async -> Bool {
        var tab: TabSelectOutcome?
        if req.selectsBeforeSwitch { tab = await selectTab(req, in: w) }
        var shown = false
        var switchReply = "no workspace target"
        if let target = workspaceFocusTarget(w) {
            let out = await reveal.reveal(target)
            shown = out.ok; switchReply = out.summary
        }
        if !shown, w.env == "local", let sel = w.selector, let run = runner,
           await run.run(["worktree", "activate", "--environment", w.env, "--worktree", sel]).error == nil {
            shown = true; switchReply = "worktree activate"
        }
        if !req.selectsBeforeSwitch, shown { tab = await selectTab(req, in: w) }
        lastReveal = [tab?.summary, switchReply].compactMap { $0 }.joined(separator: "; ")
        let name = "\(w.repo)/\(w.name)"
        switch (shown, tab?.ok == true) {
        case (true, true):
            say(L("Opened in Orca: %@", name), .success)
        case (true, false):
            say(L("Showed %@; Orca could not select the chat tab", name), .warning)
        case (false, true):
            say(L("Selected the chat tab, but Orca could not show %@ in this window", name), .warning)
        case (false, false):
            say(L("Could not open %@ agent in this window: %@", w.host, switchReply), .danger)
            return false
        }
        if front { Self.activateOrca() }
        return shown && tab?.ok == true
    }

    /// This Mac's chats through its runtime socket; a paired server's over its OrcaLink.
    private func selectTab(_ req: ChatTabRequest, in w: BoardWorkspace) async -> TabSelectOutcome {
        if w.env == "local" { return await reveal.selectTab(req) }
        do {
            _ = try await links.call(label: w.host, ChatTabRequest.method, params: req.params)
            return .selected
        } catch LinkManager.RenameError.notConnected {
            return .failed(code: "not_connected", message: "\(w.host) is not connected over OrcaLink")
        } catch {
            return .failed(code: "error", message: HostLink.short(error))
        }
    }

    private func activateLocal(_ w: BoardWorkspace, front: Bool) async -> Bool {
        guard let sel = w.selector, let run = runner else { return false }
        let r = await run.run(["worktree", "activate", "--environment", w.env, "--worktree", sel])
        if r.error == nil {
            lastReveal = "worktree activate"
            say(L("Opened in Orca: %@", "\(w.repo)/\(w.name)"), .success)
            if front { Self.activateOrca() }
            return true
        }
        return false
    }

    static func activateOrca() {
        let url = URL(fileURLWithPath: "/Applications/Orca.app")
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }

    func agent(orcaSession id: String) -> (BoardAgent, BoardWorkspace)? {
        for w in snapshot.workspaces { for a in w.agents where orcaSessionRef(a) == id || a.orcaSessionId == id { return (a, w) } }
        return nil
    }

    // MARK: Keyboard navigation

    var searching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The selectable stops of the current view, exactly as the board draws them.
    var stops: [NavStop] {
        if view == .runs {
            return runStops(runsContentNow.groups, closed: prefs.closedGroups, expanded: expandedRuns, searching: searching)
        }
        let content = boardContent(snapshot, fam, query, pinBots: prefs.showBotsBoard)
        return boardStops(content, view: view, f: fam, closed: prefs.closedGroups, expandedBots: prefs.expandedBots, searching: searching)
    }

    func moveSelection(by delta: Int) {
        selection = AgentBoardCore.moveSelection(stops, from: selection, by: delta)
    }

    /// The selected card's agent and workspace (with all its agents), when the selection is a card still on the board.
    var selectedCard: (BoardAgent, BoardWorkspace)? {
        guard case .card(let aid, let wid) = selection, let w = fam.byId[wid], let a = w.agents.first(where: { $0.id == aid }) else { return nil }
        return (a, w)
    }

    /// Enter: opens the selected card, or toggles the selected group.
    func activateSelection() {
        if let (a, w) = selectedCard { Task { await open(a, in: w) }; return }
        if case .group(let k) = selection { setGroup(k, open: prefs.closedGroups.contains(k)) }
    }

    /// R: marks the selected card's workspace read, when the card menu would offer it.
    func markSelectionRead() {
        guard let (a, w) = selectedCard, canMarkRead(a, w) else { return }
        Task { await markRead(w) }
    }

    /// ← / →: on a group header, collapse or expand it; on a card in a Projects group, ← collapses its group and
    /// selects the header.
    @discardableResult
    func collapseOrExpand(open: Bool) -> Bool {
        guard let sel = selection, let key = groupOf(sel, in: stops) else { return false }
        if !sel.isGroup && open { return false }
        setGroup(key, open: open)
        selection = .group(key)
        return true
    }

    func setGroup(_ key: String, open: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if open { prefs.closedGroups.remove(key) } else { prefs.closedGroups.insert(key) }
        }
    }

    // MARK: Replying from the card

    /// Opens the reply field on a chat card (or focuses the one already open, keeping its text). With `prefill` (the
    /// card's suggestion line, ⌘R in the switcher), an empty field takes the suggestion, all selected so typing
    /// replaces it; only while that suggestion is still the chat's current one.
    func openReply(_ a: BoardAgent, prefill: PromptSuggestion? = nil) {
        guard canReply(a) else { return }
        var select = false
        if let p = prefill, p == suggestion(for: a), replyText(replies[a.id]?.text ?? "") == nil, replies[a.id]?.editable ?? true {
            replies[a.id] = ReplyDraft(prefill: p)
            select = true
        } else if replies[a.id] == nil {
            replies[a.id] = ReplyDraft()
        }
        replyTitles[a.id] = a.title ?? a.prompt ?? L("(untitled)")
        replyFocus = ReplyFocus(id: a.id, token: (replyFocus?.token ?? 0) + 1, selectAll: select)
        syncSuggestions()
    }

    /// Tab in an empty reply field: it takes the ghost suggestion (nothing is sent).
    func acceptSuggestion(_ a: BoardAgent) -> Bool {
        guard var d = replies[a.id], d.acceptGhost(suggestion(for: a)) else { return false }
        replies[a.id] = d
        return true
    }

    /// Space on the board: the selected card's reply field, when it is a chat.
    @discardableResult
    func replyToSelection() -> Bool {
        guard let (a, _) = selectedCard, canReply(a) else { return false }
        openReply(a)
        return true
    }

    /// Esc or Cancel: closes the field and drops its text. Not while a send is running.
    func cancelReply(_ id: String) {
        guard replies[id]?.sending != true else { return }
        replies[id] = nil
        replyTitles = replyTitles.filter { replies[$0.key] != nil }
        if replyFocus?.id == id { replyFocus = nil }
        WindowHub.shared.window?.makeFirstResponder(nil)
        syncSuggestions()
    }

    /// Reply fields with text whose chat is no longer on the board (it closed, or its host went away): the banner
    /// above the cards keeps their text until the person copies or discards it.
    var orphanReplies: [(id: String, title: String, text: String, error: String?)] {
        guard loaded, !replies.isEmpty else { return [] }
        let ids = Set(snapshot.workspaces.flatMap { $0.agents.map(\.id) })
        return replies.filter { !ids.contains($0.key) && !$0.value.sending && replyText($0.value.text) != nil }
            .map { (id: $0.key, title: replyTitles[$0.key] ?? L("(untitled)"), text: $0.value.text, error: $0.value.error) }
            .sorted { $0.id < $1.id }
    }

    /// Sends the field's text, only from an explicit Send (button or Enter). On success the field closes and the
    /// card shows "Sent" or "Queued"; on failure the text stays with the error.
    func sendReply(_ a: BoardAgent, in w: BoardWorkspace) async {
        // `request` is nil for an untouched suggestion that went stale (`ReplyDraft.outdated`): never sent.
        guard var d = replies[a.id], let ref = orcaSessionRef(a), let req = d.request(ref: ref, env: w.env) else { return }
        d.sending = true
        d.error = nil
        replies[a.id] = d
        let result: SendResult
        if Self.demo {
            try? await Task.sleep(for: .milliseconds(600))
            // `AGENTBOARD_DEMO_SEND_FAIL=1`: a simulated refusal, for the failure screenshot.
            result = ProcessInfo.processInfo.environment["AGENTBOARD_DEMO_SEND_FAIL"] == "1"
                ? .failed(L("Demo data: no chat %@ on this Orca.", ref))
                : .accepted(requestId: "", queued: replyQueuesBehindPrompt(a))
        } else if let run = replyCli() {
            let raw = await run.runRaw(req.args, timeout: 45)
            result = raw.startError.map { .failed($0) } ?? parseSendResult(stdout: raw.stdout, stderr: raw.stderr, timedOut: raw.timedOut)
        } else {
            result = .failed(L("Orca CLI not found"))
        }
        var now = replies[a.id] ?? d
        if now.finish(result, sentText: req.text), case .accepted(let rid, let queued) = result {
            replies[a.id] = nil
            if replyFocus?.id == a.id { replyFocus = nil }
            let mark = ReplyMark(at: Self.clockNow, queued: queued, requestId: rid)
            replyMarks[a.id] = mark
            if !queued { expireMark(a.id, mark) }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1500))
                await self?.refresh()
            }
            if !rid.isEmpty, !Self.demo {
                replyFollowing[a.id] = rid
                Task { await follow(a, env: w.env, text: req.text, mark: mark) }
            }
        } else {
            replies[a.id] = now
        }
    }

    /// `orca agent wait` after a send: "Queued" while the message waits, "Sent" once a turn takes it, and the text
    /// back in the field when the chat refused it. Never sends again.
    private func follow(_ a: BoardAgent, env: String, text: String, mark start: ReplyMark) async {
        guard let run = replyCli() else { return }
        var mark = start
        let began = Date()
        var timeout = 15
        while Date().timeIntervalSince(began) < Double(REPLY_QUEUED_MS / 1000) {
            let raw = await run.runRaw(waitArgs(requestId: mark.requestId, env: env, timeout: timeout),
                                       timeout: TimeInterval(timeout + 20), gated: false)
            guard replyFollowing[a.id] == mark.requestId, let w = parseWaitResult(stdout: raw.stdout) else { return }
            if w.notDelivered {
                replyFollowing[a.id] = nil
                replyMarks[a.id] = nil
                var d = replies[a.id] ?? ReplyDraft(text: text)
                if replyText(d.text) == nil { d.text = text }
                d.error = w == .refused ? L("The chat refused the message: it never reached the agent.")
                                        : L("The chat's conversation was replaced before the message ran.")
                replies[a.id] = d
                return
            }
            let wasQueued = mark.queued
            mark.apply(w, now: Self.clockNow)
            // A "Sent" mark that already expired stays gone; "Queued" (or Queued -> Sent) shows.
            if mark.queued || wasQueued || replyMarks[a.id] != nil { replyMarks[a.id] = mark }
            if wasQueued && !mark.queued { expireMark(a.id, mark); await refresh() }
            if !w.queued { break }
            timeout = 60
        }
        if replyFollowing[a.id] == mark.requestId { replyFollowing[a.id] = nil }
    }

    private func expireMark(_ id: String, _ mark: ReplyMark) {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(REPLY_SENT_MS)))
            if self?.replyMarks[id] == mark { self?.replyMarks[id] = nil }
        }
    }

    /// The mark to draw on a card now, if any.
    func replyMark(_ id: String) -> ReplyMark? {
        guard let m = replyMarks[id], m.visible(now: Self.clockNow) else { return nil }
        return m
    }

    private func replyCli() -> CliRunner? {
        if let r = replyRunner { return r }
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else { return nil }
        let r = CliRunner(command: cmd, limit: 4)
        replyRunner = r
        return r
    }

    static var clockNow: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // MARK: Suggested replies

    /// The chat's current suggestion.
    func suggestion(for a: BoardAgent) -> PromptSuggestion? { suggestions.suggestion(a.orcaSessionId) }

    /// Makes the chat streams match the policy (`suggestionTargets`), whether the board window shows or not (0.9.1:
    /// always on, so a suggestion is ready when the person looks): only chats on hosts whose OrcaLink advertises the
    /// capability; working chats, and chats that need the person or are done and unread within 10 minutes; chats with
    /// an open reply field first; at most 12, newest first. Everything else is unsubscribed.
    func syncSuggestions() {
        if Self.demo {
            let book = demoSuggestions(now: 0)
            if book != suggestions { suggestions = book; suggestionsChanged() }
            return
        }
        // The board's own chats: the host picker and the filters, not the search text.
        let q = BoardQuery(view: view == .runs ? .list : view, host: prefs.host, q: "", filters: prefs.filters, now: now, profile: prefs.profileScope)
        let visible = visibleWorkspaces(snapshot, fam, q)
        let capable = Set(links.all.filter(\.suggestionsReady).map(\.label))
        let targets = suggestionTargets(visible, capable: capable, pinned: Set(replies.keys), now: now)
        if suggestionReader == nil && targets.isEmpty { return }
        let reader = suggestionReader ?? SuggestionReader(links: links) { t, e in
            Task { @MainActor in BoardStore.shared.suggestionEvent(t, e) }
        }
        suggestionReader = reader
        reader.set(targets)
        if suggestions.keep(Set(targets.map(\.sessionId))) { suggestionsChanged() }
        if targets.count != suggestionCount {
            suggestionCount = targets.count
            let hosts = Set(targets.map(\.host)).sorted().joined(separator: ", ")
            BoardLog.note("suggestions: \(targets.count) chat\(targets.count == 1 ? "" : "s") wanted (cap \(SUGGESTION_SUBSCRIPTION_CAP))\(hosts.isEmpty ? "" : " on " + hosts)")
            Task { [weak reader] in
                try? await Task.sleep(for: .seconds(3))
                BoardLog.note("suggestions: \(reader?.count ?? 0) chat streams open")
            }
        }
    }

    /// Open chat streams right now (for the log and checks).
    var suggestionStreams: Int { suggestionReader?.count ?? 0 }

    private func suggestionEvent(_ t: SuggestionTarget, _ e: SuggestionEvent) {
        let before = suggestions.suggestion(t.sessionId)
        let changed: Bool
        switch e {
        case .frame(let c, let working, let latency):
            changed = suggestions.apply(t.sessionId, c, working: working, now: Self.clockNow)
            if changed, let s = suggestions.suggestion(t.sessionId), s.id != before?.id {
                BoardLog.note("suggestion on \(t.host) \(t.sessionId.prefix(8)): \(redactedSuggestion(s.text))\(latency.map { ", \($0) ms after the turn ended" } ?? ", cached by the host")")
            }
        case .ended:
            changed = suggestions.apply(t.sessionId, .cleared, now: Self.clockNow)
        }
        if changed {
            if before != nil, suggestions.suggestion(t.sessionId) == nil { BoardLog.note("suggestion on \(t.host) \(t.sessionId.prefix(8)) dropped") }
            suggestionsChanged()
        }
    }

    /// Reply fields seeded from a suggestion that is no longer the chat's current one become outdated.
    private func suggestionsChanged() {
        guard replies.contains(where: { $0.value.seed != nil }) else { return }
        for w in snapshot.workspaces {
            for a in w.agents where replies[a.id]?.seed != nil {
                replies[a.id]?.suggestionChanged(suggestion(for: a))
            }
        }
    }

    // MARK: Card actions

    func copy(_ text: String, what: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        say(L("Copied %@", what), .success)
    }

    func markRead(_ w: BoardWorkspace) async {
        guard let sel = w.selector, let run = runner else { return }
        let r = await run.run(["worktree", "set", "--environment", w.env, "--worktree", sel, "--read"])
        if let e = r.error { say(L("Could not mark %@ read: %@", "\(w.repo)/\(w.name)", e), .danger); return }
        say(L("Marked %@ read", "\(w.repo)/\(w.name)"), .success)
        await refresh()
    }

    // MARK: Rename

    /// What the card's title shows: a title just saved, until the board's read has it.
    func cardTitle(_ a: BoardAgent) -> String? { pendingTitles[a.id]?.title ?? a.title }

    func renameAvailability(_ a: BoardAgent, _ w: BoardWorkspace) -> RenameAvailability {
        if Self.demo { return AgentBoardCore.renameAvailability(a, w, linked: true, capable: true) }
        let st = links.status(label: w.host)
        return AgentBoardCore.renameAvailability(a, w, linked: st?.source == .link, capable: st?.rename ?? false)
    }

    /// Rename…: the card's title becomes a field with the current title selected.
    func startRename(_ a: BoardAgent, in w: BoardWorkspace) {
        guard renameAvailability(a, w) == .available else { return }
        selection = .card(agent: a.id, ws: w.id)
        renaming = RenameDraft(agentId: a.id, text: cardTitle(a) ?? "")
    }

    func cancelRename() { renaming = nil }

    /// E: renames the selected chat, when its menu would offer Rename….
    func renameSelection() -> Bool {
        guard let (a, w) = selectedCard, renameAvailability(a, w) == .available else { return false }
        startRename(a, in: w)
        return true
    }

    /// Enter in the title field: sends the rename over the host's OrcaLink, shows the new title at once, and lets the
    /// push bring Orca's answer. An empty title changes nothing (Orca has no way back to its automatic name).
    func commitRename() {
        guard let d = renaming else { return }
        renaming = nil
        guard let (a, w) = agentById(d.agentId) else { return }
        if normalizedChatName(d.text).isEmpty { say(L("A chat name can't be empty"), .warning); return }
        guard let req = renameRequest(sessionId: a.orcaSessionId, title: d.text, current: cardTitle(a)) else { return }
        pendingTitles[a.id] = PendingTitle(title: req.optimisticTitle, until: now + 10_000)
        if Self.demo {
            demoTitles[a.id] = req.optimisticTitle
            Task { await refresh() }
            return
        }
        Task {
            do {
                try await links.rename(label: w.host, req)
                await refresh(only: [w.host])
            } catch {
                pendingTitles[a.id] = nil
                say(renameErrorText(error), .danger)
            }
        }
    }

    private func agentById(_ id: String) -> (BoardAgent, BoardWorkspace)? {
        for w in snapshot.workspaces { if let a = w.agents.first(where: { $0.id == id }) { return (a, w) } }
        return nil
    }

    private func renameErrorText(_ e: Error) -> String {
        switch e {
        case LinkManager.RenameError.notConnected: return L("Could not rename the chat: its machine is not connected over OrcaLink.")
        case LinkManager.RenameError.notApplied: return L("Orca did not apply the new name. Try again.")
        default: return L("Could not rename the chat: %@", HostLink.short(e))
        }
    }

    func say(_ text: String, _ tone: Toast.Tone = .info) {
        let t = Toast(text: text, tone: tone)
        withAnimation(.easeOut(duration: 0.15)) { toast = t }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(tone == .danger ? 6 : 3))
            if !Task.isCancelled { withAnimation { if self?.toast?.id == t.id { self?.toast = nil } } }
        }
    }
}
