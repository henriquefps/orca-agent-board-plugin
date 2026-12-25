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

/// A toast on screen (its text and tone are Core's `BoardToast`).
struct Toast: Equatable, Identifiable { let id = UUID(); var text: String; var tone: Tone
    typealias Tone = ToastTone }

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
    /// "Close merged worktrees": the uncommitted check, the confirmation and its run (Core's `CloseMergedController`).
    private(set) lazy var close = CloseMergedController(
        demo: Self.demo, snapshot: { [unowned self] in self.snapshot }, status: { [unowned self] in self.prCache.status($0) },
        refresh: { [weak self] in await self?.refresh() },
        remove: { [weak self] w in await self?.removeWorktree(w) ?? .failed(L("Orca CLI not found")) },
        say: { [weak self] t in self?.say(t.text, t.tone) },
        onChange: { [weak self] in self?.objectWillChange.send() })
    var dirty: [String: DirtyState] { close.dirty }
    var closeSheet: CloseSheetRequest? { get { close.sheet } set { close.sheet = newValue } }
    var closing: ClosingRun? { close.run }

    /// The open reply fields, their marks and what a send does next (Core's `ReplyController`).
    private(set) lazy var reply: ReplyController = {
        let r = ReplyController(
            sender: { [unowned self] in self.replySender() }, refresh: { [weak self] in await self?.refresh() },
            onChange: { [weak self] in self?.objectWillChange.send() })
        r.onSent = { [weak self] a in if let self, !Self.demo, let sid = a.orcaSessionId { self.feed.sent(sid) } }
        return r
    }()
    var replies: [String: ReplyDraft] { reply.drafts }
    var replyFocus: ReplyFocus? { reply.focus }
    private var replyRunner: CliRunner?

    /// Orca's suggested replies (memory only) and the chat streams that keep them (`AgentBoardLink.SuggestionFeed`).
    private(set) lazy var feed: SuggestionFeed = {
        let f = SuggestionFeed(links: links) { BoardLog.note($0) }
        f.onChange = { [weak self] in
            guard let self else { return }
            self.objectWillChange.send()
            self.reply.suggestionsChanged(self.snapshot) { self.suggestion(for: $0) }
        }
        return f
    }()
    private var suggestionPrefs: AnyCancellable?
    /// When the read that built the current snapshot began, ms since 1970.
    private var readStartedAt: Int64 = 0

    private var gh: GitHubClient?
    private var ghCheckedAt: Date?
    private var ghLogged = false
    private var prBusy = false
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
    /// One refresh at a time; the ones asked for meanwhile run right after.
    private var refreshQueue = RefreshQueue()
    var parityRunning = false
    /// Each host's health and last good answer, the hosts known so far, when the last full read began (memory only).
    private var readState = BoardReadState()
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
    var query: BoardQuery { prefs.model.query(view: view, search: search, now: now, in: snapshot) }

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

    /// One poll tick (`PollPolicy`): hosts whose OrcaLink pushes changes only every 60 s (a safety net), the others
    /// every 15 s.
    private func pollTick() async {
        let pushed = Set(links.all.filter { $0.source == .link && $0.push }.map(\.label))
        switch readState.pollDue(hosts: snapshot.hosts, pushed: pushed, now: Date()) {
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
        guard refreshQueue.begin(only: only) else { return }
        refreshing = true
        let started = Date()
        await read(only: only)
        refreshing = false
        logPushLatency(only ?? Set(snapshot.hosts), readStarted: started)
        switch refreshQueue.end() {
        case .all: await refresh()
        case .only(let next): await refresh(only: next)
        case .none: break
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
        readState.began(only: only, loaded: loaded, at: t0)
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
        let fr = await Self.fetch(run, floating: prefs.floatingChats, cache: cache, fallback: readState.lastHosts,
                                  offline: loaded ? Self.fakeOffline : [], links: links, only: loaded ? only : nil)
        var snap = readState.snapshot(fr, now: Int64(Date().timeIntervalSince1970 * 1000))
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

    private func apply(_ read: BoardSnapshot) {
        let s = read.withoutTaskRecords { _ in nil } // the list is the phone's
        if Self.renderTiming { logRenderTime(cards: s.workspaces.reduce(0) { $0 + $1.agents.count }) }
        snapshot = s
        fam = family(s.workspaces)
        let followed = followRemotes(prefs.profiles, s)
        if followed != prefs.profiles { prefs.profiles = followed }
        now = Int64(Date().timeIntervalSince1970 * 1000)
        if !pendingTitles.isEmpty { pendingTitles = livePendingTitles(pendingTitles, Array(fam.byId.values), now: now) }
        loaded = true
        if !prefs.host.isEmpty && !s.hosts.isEmpty && !s.hosts.contains(prefs.host) { prefs.host = "" }
        if !Self.demo { feed.dropWorking(s.workspaces, readStartedAt: readStartedAt) }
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
    var prIdle: Bool { !prBusy && !close.checking }

    /// Rows for the close sheet: eligible worktrees and the ones that can't be verified.
    var closeRowsNow: [CloseRow] { close.rows }
    var closableCount: Int { close.closableCount }
    func closeRow(_ w: BoardWorkspace) -> CloseRow? { close.row(w.id) }

    /// Asks `gh` for the PRs that are due (never more than once a minute each, merged and closed ones once), then
    /// checks the close candidates for uncommitted changes. Runs beside the agent polling and never holds it up:
    /// without `gh`, or signed out, it logs once and shows nothing.
    func refreshPullRequests() async {
        if Self.demo {
            prCache = demoPrStatuses()
            await close.refreshDirty()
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
        await close.refreshDirty()
    }

    // MARK: Closing merged worktrees

    /// Opens the confirmation sheet: every row, or only `only` (a header's "Close worktree…").
    func openCloseSheet(only: String? = nil) async { await close.open(only: only) }

    /// Removes the confirmed worktrees (Core's `CloseMergedController.confirm`).
    func closeConfirmed(_ ids: [String]) async { await close.confirm(ids) }

    /// One confirmed, rechecked worktree: `orca worktree rm` (demo data hides it).
    private func removeWorktree(_ w: BoardWorkspace) async -> CloseOutcome {
        if Self.demo {
            try? await Task.sleep(for: .milliseconds(700))
            demoRemoved.insert(w.id)
            return .closed
        }
        guard let args = removeArgs(w), let cli = runner else { return .failed(L("Orca CLI not found")) }
        let r = await cli.run(args, timeout: 180)
        return r.error.map { .failed($0) } ?? .closed
    }

    /// What one poll learned (Core's `HostRead`).
    typealias HostRead = AgentBoardCore.HostRead

    /// The demo's three hosts with a scripted outage or slow host, through the same tracker and stale merge.
    private func demoHealthSnapshot(now: Int64) -> BoardSnapshot {
        let scenario = Self.demoHealth ?? "online"
        let fresh = demoHostData(now: now, third: true)
        let away = scenario == "offline" ? "Build server" : nil
        if readState.tracker.hosts.isEmpty {
            // Before the outage: every host answered 6 minutes ago, so the cache holds their data.
            let then = now - 6 * 60_000
            for d in fresh { readState.tracker.record(HostFetch(host: d.host.label, at: then, durationMs: 350)) }
            _ = mergeStale(fresh, tracker: readState.tracker, cache: &readState.staleCache, now: then)
            if let away { readState.tracker.record(HostFetch(host: away, at: now - 4 * 60_000, durationMs: 30_000, error: "connect ECONNREFUSED")) }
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
        var s = readState.snapshot(fr, now: now)
        s.at = now
        return s
    }

    /// One read cycle (`BoardRead.fetch`) with this Mac's connection layer.
    nonisolated static func fetch(_ run: CliRunner, floating: Bool, cache: ReadCache, fallback: [CliHost], offline: Set<String>,
                                  links: LinkReading? = nil, only: Set<String>? = nil) async -> HostRead {
        await BoardRead.fetch(run, floating: floating, cache: cache, fallback: fallback, offline: offline,
                              links: links.map(BoardLinkAdapter.init), only: only, localName: L("this Mac"))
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
        // A host the health strip has as offline is not asked (it would only time out): its last Runs stay.
        let hosts = readState.runsHosts(only: Self.onlyRunsHost)
        let days: Int? = showOlderRuns ? nil : runsQuery.days
        let t0 = Date()
        let fresh = await RunsReader.read(run, hosts: hosts.ask, now: now, days: days, cache: runsCache)
        let merged = mergeRunsAnswers(hosts: hosts.all, fresh: fresh, lastGood: &runsLastGood)
        runs = mergeRuns(merged.data)
        runsErrors = merged.errors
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

    /// Opens the agent (or the workspace's newest agent) in this Mac's Orca window (`openAgent`). `bringToFront`
    /// overrides the setting (the switcher's ⌘Enter). Returns whether Orca opened it; the toast says what happened
    /// either way. The switcher's Recent list remembers `remember` (by default the agent, or the workspace without one).
    @discardableResult
    func open(_ a: BoardAgent?, in w: BoardWorkspace, bringToFront: Bool? = nil, remember: String? = nil) async -> Bool {
        let front = bringToFront ?? prefs.bringOrcaToFront
        prefs.rememberOpen(openRecentKey(agent: a, workspace: w, remember: remember))
        if Self.demo { say(L("Demo data: nothing to open in Orca"), .info); return false }
        let r = await openAgent(a, in: w, via: MacOpener(client: reveal, links: links, runner: runner))
        if let reply = r.lastReveal { lastReveal = reply }
        say(r.toast)
        if r.activate && front { Self.activateOrca() }
        return r.opened
    }

    static func activateOrca() {
        let url = URL(fileURLWithPath: "/Applications/Orca.app")
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }

    func agent(orcaSession id: String) -> (BoardAgent, BoardWorkspace)? { findAgent(orcaSession: id, in: snapshot) }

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
    var selectedCard: (BoardAgent, BoardWorkspace)? { AgentBoardCore.selectedCard(selection, fam) }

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
        guard let key = AgentBoardCore.collapseOrExpand(selection, stops: stops, open: open) else { return false }
        setGroup(key, open: open)
        selection = .group(key)
        return true
    }

    func setGroup(_ key: String, open: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) {
            prefs.model.setGroup(key, open: open)
        }
    }

    // MARK: Replying from the card

    /// Opens the reply field on a chat card (or focuses the one already open, keeping its text). With `prefill` (the
    /// card's suggestion line, ⌘R in the switcher), an empty field takes the suggestion, all selected so typing
    /// replaces it; only while that suggestion is still the chat's current one.
    func openReply(_ a: BoardAgent, prefill: PromptSuggestion? = nil) {
        guard reply.open(a, prefill: prefill, current: suggestion(for: a)) else { return }
        syncSuggestions()
    }

    func setReplyText(_ id: String, _ text: String) { reply.setText(id, text) }

    /// Tab in an empty reply field: it takes the ghost suggestion (nothing is sent).
    func acceptSuggestion(_ a: BoardAgent) -> Bool { reply.acceptGhost(a.id, current: suggestion(for: a)) }

    /// Space on the board: the selected card's reply field, when it is a chat.
    @discardableResult
    func replyToSelection() -> Bool {
        guard let (a, _) = selectedCard, canReply(a) else { return false }
        openReply(a)
        return true
    }

    /// Esc or Cancel: closes the field and drops its text. Not while a send is running.
    func cancelReply(_ id: String) {
        guard reply.cancel(id) else { return }
        WindowHub.shared.window?.makeFirstResponder(nil)
        syncSuggestions()
    }

    /// Reply fields with text whose chat is no longer on the board (it closed, or its host went away): the banner
    /// above the cards keeps their text until the person copies or discards it.
    var orphanReplies: [OrphanReply] { reply.orphans(snapshot, loaded: loaded) }

    /// Sends the field's text, only from an explicit Send (button or Enter).
    func sendReply(_ a: BoardAgent, in w: BoardWorkspace) async { await reply.send(a, in: w) }

    /// The mark to draw on a card now, if any.
    func replyMark(_ id: String) -> ReplyMark? { reply.mark(id, now: Self.clockNow) }

    private func replySender() -> ReplySending? {
        if Self.demo { return DemoReplySender() }
        if let r = replyRunner { return CliReplySender(runner: r) }
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else { return nil }
        let r = CliRunner(command: cmd, limit: 4)
        replyRunner = r
        return CliReplySender(runner: r)
    }

    static var clockNow: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // MARK: Suggested replies

    /// The chat's current suggestion.
    func suggestion(for a: BoardAgent) -> PromptSuggestion? { feed.suggestion(for: a) }
    var suggestions: SuggestionBook { feed.book }

    /// Makes the chat streams match the policy (`SuggestionFeed.sync`), whether the board window shows or not.
    func syncSuggestions() {
        if Self.demo { feed.setDemo(demoSuggestions(now: 0)); return }
        // The board's own chats: the host picker and the filters, not the search text.
        let q = prefs.model.query(view: view == .runs ? .list : view, search: "", now: now)
        feed.sync(visibleWorkspaces(snapshot, fam, q), pinned: reply.pinned, now: now)
    }

    /// Open chat streams right now (for the log and checks).
    var suggestionStreams: Int { feed.streams }

    // MARK: Card actions

    func copy(_ text: String, what: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        say(L("Copied %@", what), .success)
    }

    /// The workspace flag and every chat's read mark (`markWorkspaceRead`).
    func markRead(_ w: BoardWorkspace) async {
        let r = await markWorkspaceRead(w, cli: runner, via: MacOpener(client: reveal, links: links, runner: runner))
        say(r.toast)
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
        guard let (a, w) = findAgent(id: d.agentId, in: snapshot) else { return }
        let req: RenameRequest
        switch AgentBoardCore.commitRename(d, sessionId: a.orcaSessionId, current: cardTitle(a), now: now) {
        case .refused(let t): say(t); return
        case .unchanged: return
        case .send(let r, let pending): req = r; pendingTitles[a.id] = pending
        }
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
                say(Self.renameFailure(error).text, .danger)
            }
        }
    }

    private static func renameFailure(_ e: Error) -> RenameFailure {
        switch e {
        case LinkManager.RenameError.notConnected: return .notConnected
        case LinkManager.RenameError.notApplied: return .notApplied
        default: return .other(HostLink.short(e))
        }
    }

    func say(_ t: BoardToast) { say(t.text, t.tone) }

    func say(_ text: String, _ tone: Toast.Tone = .info) {
        let t = Toast(text: text, tone: tone)
        withAnimation(.easeOut(duration: 0.15)) { toast = t }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(toastSeconds(tone)))
            if !Task.isCancelled { withAnimation { if self?.toast?.id == t.id { self?.toast = nil } } }
        }
    }
}

/// The calls `openAgent` makes, on this Mac (`BoardOpener`, shared with the Linux engine).
typealias MacOpener = BoardOpener
