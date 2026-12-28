import AgentBoardCore
import AgentBoardLink
import Foundation
import OrcaLink

public let ENGINE_VERSION = "0.12.0"
public let PROTOCOL_VERSION = 1

/// A failed intent, as the `reply` says it.
public struct IntentError: Error, Equatable {
    public var code: String
    public var message: String
    public init(_ code: String, _ message: String) { self.code = code; self.message = message }
    static func bad(_ m: String) -> IntentError { IntentError("bad_request", m) }
    static func notFound(_ m: String) -> IntentError { IntentError("not_found", m) }
}

/// The board without a window: the read cycle, the board's state, the intents. The same work as the Mac app's `BoardStore`,
/// with Core's rules; what it shows goes out as `state` lines (`ViewModels`).
@MainActor
public final class Engine {
    public struct Options {
        public var paths = EnginePaths()
        /// A fixed CLI (tests); nil resolves `OrcaCLI` on every read, as the Mac app does.
        public var cli: CliRunner?
        /// The opening calls (tests); nil uses `BoardOpener` over the runtime socket, OrcaLink and the CLI.
        public var opener: OrcaOpening?
        /// OrcaLink (nil: every machine through the CLI, as in tests).
        public var links: LinkManager?
        /// Pull request status through `gh`.
        public var pullRequests = true
        /// The reply send route (tests); nil uses the Orca CLI (demo data fakes it).
        public var replySender: ReplySending?
        /// Read Orca on `start` (false: tests drive `refresh` themselves).
        public var poll = true
        /// Invented data (Core's demo board) instead of Orca: for screenshots and checks. Nothing is read, opened,
        /// renamed or paired for real.
        public var demo = false
        public init() {}
    }

    let opts: Options
    let storage: PrefsStorage
    let send: (String) -> Void
    let avatars: AvatarCache
    public internal(set) var prefs: BoardPrefs
    public internal(set) var inputs = BoardInputs()

    private let cache = ReadCache()
    private var readState = BoardReadState()
    private var refreshQueue = RefreshQueue()
    private var runner: CliRunner?
    private var debouncer: Debouncer?
    private var watch = NeedsYouWatch()
    private var envJSON: JSON = .null
    private var gh: GitHubClient?
    private var ghCheckedAt: Date?
    private var prBusy = false
    private var runsBusy = false
    private let runsCache = RunsCache()
    private var runsRunner: CliRunner?
    private var runsLastGood: [String: RunsHostData] = [:]
    private var tasks: [Task<Void, Never>] = []
    private var emitPending = false
    private var lastSections: [String: Data] = [:]
    private var seq = 0
    private let reveal = RevealClient()
    var demoTitles: [String: String] = [:]
    var demoRemoved: Set<String> = []
    private var readStartedAt: Int64 = 0
    private var replyRunner: CliRunner?

    /// The reply fields and what a send does next (Core's `ReplyController`).
    public private(set) lazy var reply: ReplyController = {
        let r = ReplyController(
            sender: { [unowned self] in self.replySender() }, refresh: { [weak self] in await self?.refresh() },
            onChange: { [weak self] in self?.changed() })
        r.onSent = { [weak self] a in
            if let sid = a.orcaSessionId { self?.feed?.sent(sid) }
            self?.onSent?(a.id)
        }
        return r
    }()
    /// Orca's suggested replies over OrcaLink (none without links; demo data has a fixed book).
    private lazy var feed: SuggestionFeed? = {
        guard let links = opts.links, !opts.demo else { return nil }
        let f = SuggestionFeed(links: links) { log($0) }
        f.onChange = { [weak self] in
            guard let self else { return }
            self.changed()
            self.reply.suggestionsChanged(self.inputs.snapshot) { self.suggestion(for: $0) }
        }
        return f
    }()
    /// "Close merged worktrees" (Core's `CloseMergedController`).
    public private(set) lazy var close = CloseMergedController(
        demo: opts.demo, snapshot: { [unowned self] in self.inputs.snapshot }, status: { [unowned self] in self.inputs.prs.status($0) },
        refresh: { [weak self] in await self?.refresh() },
        remove: { [weak self] w in await self?.removeWorktree(w) ?? .failed(L("Orca CLI not found")) },
        say: { [weak self] t in self?.say(t) }, onChange: { [weak self] in self?.changed() })

    public init(storage: PrefsStorage, send: @escaping (String) -> Void, options: Options = Options()) {
        self.opts = options
        self.storage = storage
        self.send = send
        self.avatars = AvatarCache(dir: options.paths.avatarDir)
        prefs = BoardPrefs.load(storage)
        if options.demo { prefs.profiles = Demo.profiles }
        inputs.prefs = prefs
        inputs.view = prefs.defaultView
        inputs.now = Self.clock
        let cache = avatars
        inputs.avatarFile = { key, png in cache.file(key: key, png: png) }
    }

    static var clock: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // MARK: Lifecycle

    public func hello() -> String {
        let lang = StringsFile.language()
        return Wire.line([
            "type": WireValue.string("hello"), "protocol": .int(Int64(PROTOCOL_VERSION)), "engine": .string(ENGINE_VERSION),
            "locale": .string(lang), "settingsPath": .string(opts.paths.settingsFile), "logPath": .string(opts.paths.logFile),
            "avatarDir": .string(opts.paths.avatarDir),
        ])
    }

    /// Starts the links, the poll, the Runs poll and the clock.
    public func start() {
        if let links = opts.links {
            debouncer = Debouncer(quietMs: 400, maxWaitMs: 1_500) { [weak self] labels in await self?.refresh(only: labels) }
            _ = links.observe { [weak self] key, event in Task { @MainActor in self?.linkEvent(key, event) } }
        }
        guard opts.poll else { return }
        tasks.append(Task { [weak self] in
            await self?.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(PollPolicy.tickSeconds) * 1_000_000_000)
                await self?.pollTick()
            }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(RUNS_REFRESH_SECONDS) * 1_000_000_000)
                if let self, self.inputs.view == .runs { await self.refreshRuns() }
            }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                self?.tick()
            }
        })
    }

    public func stop() {
        for t in tasks { t.cancel() }
        tasks = []
        feed?.stop()
        opts.links?.stopAll()
    }

    private func tick() {
        inputs.now = Self.clock
        if !inputs.pendingTitles.isEmpty { inputs.pendingTitles = livePendingTitles(inputs.pendingTitles, inputs.snapshot.workspaces, now: inputs.now) }
        syncSuggestions()
        changed()
    }

    // MARK: Emitting

    /// Something changed: one `state` goes out shortly, with the sections that differ from the last one sent.
    public func changed() {
        guard !emitPending else { return }
        emitPending = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000)
            self?.emit()
        }
    }

    /// `--serve`: called instead of sending one `state` line, so each browser gets its own (`Server`).
    public var fanout: ((_ full: Bool) -> Void)?
    /// `--serve`: each new snapshot, for the phones' notifications (`PushCenter`).
    public var onSnapshot: ((BoardSnapshot) -> Void)?
    /// The title of a task of the list, by the id its record carries (`Tasks.title`).
    public var taskTitle: ((String) -> String?)?
    /// `--serve`: the person sent a chat a message (the card's id), for the Inbox.
    public var onSent: ((_ cardId: String) -> Void)?
    /// `--serve`: the tasks' ledger, whose pull requests and releases are asked about too.
    weak var ledger: Tasks?
    /// `--serve`: the bots' apps, for the Bots tab.
    weak var botApps: BotApps?
    /// Tests: every chat's host is this port.
    var chatPortOverride: ChatPort?
    /// Tests, with `chatPortOverride`: the other machines.
    var chatPeersOverride: [(host: String, port: ChatPort)] = []
    /// Tests: the computers `usage.accounts` asks.
    var accountHostsOverride: [AccountHost]?

    /// The `state` line now: `full` has every section; otherwise only those that changed (nil when none did).
    @discardableResult
    public func emit(full: Bool = false) -> String? {
        emitPending = false
        prepareInputs()
        if let fanout { fanout(full); return nil }
        guard let line = stateLine(full: full, last: &lastSections, seq: &seq) else { return nil }
        send(line)
        return line
    }

    func prepareInputs() {
        inputs.prefs = prefs
        inputs.links = opts.demo ? Demo.links : (opts.links?.all ?? [])
        inputs.cliResolved = OrcaCLI.resolve(override: prefs.cliPath)
        inputs.replies = reply.drafts
        inputs.replyMarks = reply.marks
        inputs.replyFocus = reply.focus
        inputs.replyRevs = reply.textRevs
        inputs.orphans = reply.orphans(inputs.snapshot, loaded: inputs.loaded)
        inputs.suggestions = opts.demo ? demoSuggestions(now: 0) : (feed?.book ?? SuggestionBook())
        inputs.apps = botApps?.tabs ?? [:]
        inputs.absentBots = botApps?.absent ?? []
        inputs.closeDirty = close.dirty
        inputs.closeSheet = close.sheet
        inputs.closeRun = close.run
    }

    /// One `state` line from `inputs` as they are, with the sections that differ from `last` (every one when `full`).
    public func stateLine(full: Bool, last: inout [String: Data], seq: inout Int) -> String? {
        let enc = Wire.encoder
        func data<T: Encodable>(_ v: T) -> Data { (try? enc.encode(v)) ?? Data() }
        let header = ViewModels.header(inputs), board = ViewModels.board(inputs), machines = ViewModels.machines(inputs)
        let profiles = ViewModels.profiles(inputs), settings = ViewModels.settings(inputs), tray = ViewModels.tray(inputs)
        let close = ViewModels.close(inputs)
        let bots = inputs.mobileLinks ? ViewModels.bots(inputs) : nil
        var now: [String: Data] = ["header": data(header), "board": data(board), "machines": data(machines),
                                   "profiles": data(profiles), "settings": data(settings), "tray": data(tray), "close": data(close)]
        if let bots { now["bots"] = data(bots) }
        let changedKeys = Set(now.keys.filter { full || last[$0] != now[$0] })
        if changedKeys.isEmpty { return nil }
        last = now
        seq += 1
        let msg = StateMessage(
            full: full, seq: seq,
            header: changedKeys.contains("header") ? header : nil, board: changedKeys.contains("board") ? board : nil,
            machines: changedKeys.contains("machines") ? machines : nil, profiles: changedKeys.contains("profiles") ? profiles : nil,
            settings: changedKeys.contains("settings") ? settings : nil, tray: changedKeys.contains("tray") ? tray : nil,
            close: changedKeys.contains("close") ? close : nil, bots: changedKeys.contains("bots") ? bots : nil)
        return Wire.line(msg)
    }

    func say(_ text: String, _ tone: ToastTone = .info) {
        let toneName: String = ViewModels.toneName(tone)
        send(Wire.line(["type": WireValue.string("toast"), "text": .string(text), "tone": .string(toneName),
                        "seconds": .int(Int64(toastSeconds(tone)))]))
    }
    func say(_ t: BoardToast) { say(t.text, t.tone) }

    func updatePrefs(_ change: (inout BoardPrefs) -> Void) {
        let old = prefs
        change(&prefs)
        if prefs != old { prefs.save(changedFrom: old, to: storage); changed(); syncSuggestions() }
    }

    /// The profiles as they are saved: this computer's app and the phone's engine both change them. Before a
    /// change here, and when they change.
    func reloadProfiles() {
        guard !opts.demo, let saved = (storage as? SharedPrefs)?.saved(PrefKey.profiles) else { return }
        let fresh = decodeProfiles(saved)
        if fresh != prefs.profiles { prefs.profiles = fresh; changed() }
    }

    // MARK: Reading Orca

    private func pollTick() async {
        let pushed = Set((opts.links?.all ?? []).filter { $0.source == .link && $0.push }.map(\.label))
        switch readState.pollDue(hosts: inputs.snapshot.hosts, pushed: pushed, now: Date()) {
        case nil: await refresh()
        case let only? where !only.isEmpty: await refresh(only: only)
        default: break
        }
    }

    private func linkEvent(_ key: String, _ event: HostLinkEvent) {
        changed()
        guard let label = opts.links?.status(key)?.label else { return }
        switch event {
        case .changed, .connected: debouncer?.signal(label)
        case .phase(let p):
            log("OrcaLink \(label) \(Self.phaseLog(p))")
            if p.isDown || p == .unpaired || p == .connected { debouncer?.signal(label) }
        }
    }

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

    func cli() -> CliRunner? {
        if let c = opts.cli { return c }
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else { return nil }
        if let r = runner, r.commandPath == cmd { return r }
        let r = CliRunner(command: cmd)
        runner = r
        return r
    }

    /// Reads every machine (or with `only` just those), queued behind a read that runs.
    public func refresh(only: Set<String>? = nil) async {
        guard refreshQueue.begin(only: only) else { return }
        inputs.refreshing = true
        changed()
        await read(only: only)
        inputs.refreshing = false
        changed()
        switch refreshQueue.end() {
        case .all: await refresh()
        case .only(let next): await refresh(only: next)
        case .none: break
        }
    }

    private func read(only: Set<String>?) async {
        if opts.demo {
            var s = Demo.snapshot(now: Self.clock, titles: demoTitles)
            s.workspaces.removeAll { demoRemoved.contains($0.id) }
            apply(s); return
        }
        let t0 = Date()
        readStartedAt = Int64(t0.timeIntervalSince1970 * 1000)
        readState.began(only: only, loaded: inputs.loaded, at: t0)
        guard let run = cli() else {
            var s = BoardSnapshot(); s.notices = [NOTICE_NO_CLI]
            apply(s); return
        }
        let links = opts.links.map(BoardLinkAdapter.init)
        let fr = await BoardRead.fetch(run, floating: prefs.floatingChats, cache: cache, fallback: readState.lastHosts, offline: [],
                                       links: links, only: inputs.loaded ? only : nil, localName: L("this computer"))
        if let e = cache.envs { envJSON = e.json }
        var snap = readState.snapshot(fr, now: Self.clock)
        snap.at = Self.clock
        snap.tookMs = Int(Date().timeIntervalSince(t0) * 1000)
        apply(snap)
    }

    func apply(_ read: BoardSnapshot) {
        let s = read.withoutTaskRecords { taskTitle?($0) }
        inputs.snapshot = s
        inputs.now = Self.clock
        inputs.hiddenEnvironments = hiddenEnvironments(envJSON)
        if !inputs.pendingTitles.isEmpty { inputs.pendingTitles = livePendingTitles(inputs.pendingTitles, s.workspaces, now: inputs.now) }
        inputs.loaded = true
        if !prefs.host.isEmpty && !s.hosts.isEmpty && !s.hosts.contains(prefs.host) { updatePrefs { $0.host = "" } }
        if followRemotes(prefs.profiles, s) != prefs.profiles {
            reloadProfiles()
            updatePrefs { $0.profiles = followRemotes($0.profiles, s) }
        }
        let fresh = watch.update(s, family(s.workspaces))
        if prefs.notifyNeedsYou, let n = needsYouNote(fresh, s) {
            var m: [String: WireValue] = ["type": .string("notify"), "title": .string(n.title), "key": .string(n.key)]
            if let st = n.subtitle { m["subtitle"] = .string(st) }
            if let b = n.body { m["body"] = .string(b) }
            send(Wire.line(m))
        }
        onSnapshot?(s)
        feed?.dropWorking(s.workspaces, readStartedAt: readStartedAt)
        syncSuggestions()
        changed()
        if opts.pullRequests { Task { await refreshPullRequests() } }
    }

    /// `gh` for the PRs that are due (at most once a minute each; merged and closed ones once). Without `gh`, or
    /// signed out, PRs show as `unknown`.
    func refreshPullRequests() async {
        if opts.demo { inputs.prs = demoPrStatuses(); await close.refreshDirty(); changed(); return }
        if prBusy { return }
        prBusy = true
        defer { prBusy = false }
        if gh == nil || ghCheckedAt.map({ Date().timeIntervalSince($0) > 600 }) == true {
            ghCheckedAt = Date()
            let client = GitHubClient()
            if let why = await Task.detached(operation: { client.unavailableReason() }).value {
                if gh == nil { log("pull request status off: \(why)") }
                gh = nil
                return
            }
            gh = client
        }
        guard let gh else { return }
        let due = inputs.prs.due(prRefs(inputs.snapshot.workspaces) + (ledger?.prRefs ?? []), now: Self.clock)
        if !due.isEmpty { await fetchPullRequests(due, gh); ledger?.factsChanged() }
        await refreshReleases(gh)
        // The close candidates' uncommitted check (at most once a minute each).
        await close.refreshDirty()
    }

    private func fetchPullRequests(_ due: [(owner: String, name: String, numbers: [Int])], _ gh: GitHubClient) async {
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
        let now = Self.clock
        for (owner, name, asked, answer) in answers { inputs.prs.store(owner: owner, name: name, asked: asked, answer: answer ?? [:], at: now) }
        changed()
    }

    /// Every machine's Runs (read only while the Runs view shows).
    public func refreshRuns() async {
        if runsBusy { return }
        runsBusy = true
        defer { runsBusy = false }
        if opts.demo {
            inputs.runs = mergeRuns(demoRuns(now: Self.clock)); inputs.runsAt = Self.clock; inputs.runsLoaded = true
            changed(); return
        }
        guard let cli = cli() else { inputs.runsLoaded = true; changed(); return }
        for _ in 0..<150 where !inputs.loaded { try? await Task.sleep(nanoseconds: 200_000_000) }
        let run = opts.cli ?? runsRunner ?? CliRunner(command: cli.commandPath, limit: 3)
        runsRunner = run
        let hosts = readState.runsHosts()
        let days: Int? = inputs.showOlderRuns ? nil : RunsQuery(inputs.query, showOlder: inputs.showOlderRuns).days
        let fresh = await RunsReader.read(run, hosts: hosts.ask, now: Self.clock, days: days, cache: runsCache)
        let merged = mergeRunsAnswers(hosts: hosts.all, fresh: fresh, lastGood: &runsLastGood)
        inputs.runs = mergeRuns(merged.data)
        inputs.runsErrors = merged.errors
        inputs.runsAt = Self.clock
        inputs.runsLoaded = true
        changed()
    }

    // MARK: Replies and suggestions

    func replySender() -> ReplySending? {
        if let s = opts.replySender { return s }
        if opts.demo { return DemoReplySender() }
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else { return nil }
        if let r = replyRunner, r.commandPath == cmd { return CliReplySender(runner: r) }
        let r = CliRunner(command: cmd, limit: 4)
        replyRunner = r
        return CliReplySender(runner: r)
    }

    /// The chat's current suggestion (none while it works or is blocked on a prompt).
    func suggestion(for a: BoardAgent) -> PromptSuggestion? {
        opts.demo ? demoSuggestions(now: 0).suggestion(for: a) : feed?.suggestion(for: a)
    }

    /// The phone's open chat: what its stream says about the suggestion, and the messages the person sends from it.
    func chatSuggestion(_ sessionRef: String, _ c: SuggestionChange, working: Bool?) { feed?.note(sessionRef, c, working: working) }
    func chatSent(_ sessionRef: String) { feed?.sent(sessionRef) }

    /// The chat streams follow the board's own chats (the host picker and the filters, not the search), as on the Mac.
    func syncSuggestions() {
        guard let feed else { return }
        let q = prefs.query(view: inputs.view == .runs ? .list : inputs.view, search: "", now: inputs.now, in: inputs.snapshot)
        feed.sync(visibleWorkspaces(inputs.snapshot, inputs.family, q), pinned: reply.pinned, now: inputs.now)
    }

    // MARK: Closing merged worktrees

    /// One confirmed, rechecked worktree: `orca worktree rm --force` on its host (demo data hides it).
    func removeWorktree(_ w: BoardWorkspace) async -> CloseOutcome {
        if opts.demo {
            try? await Task.sleep(nanoseconds: 700_000_000)
            demoRemoved.insert(w.id)
            return .closed
        }
        guard let args = removeArgs(w), let run = cli() else { return .failed(L("Orca CLI not found")) }
        let r = await run.run(args, timeout: 180)
        log("close worktree \(w.host)/\(w.name): \(r.error ?? "closed")")
        return r.error.map { .failed($0) } ?? .closed
    }

    // MARK: Opening, renaming

    func opener() -> OrcaOpening? {
        if let o = opts.opener { return o }
        guard let links = opts.links else { return nil }
        return BoardOpener(client: reveal, links: links, runner: cli())
    }

    /// Opens the agent (or the workspace's newest agent) in this computer's Orca window.
    public func open(_ a: BoardAgent?, in w: BoardWorkspace, remember: String? = nil) async -> OpenResult {
        updatePrefs { $0.rememberOpen(openRecentKey(agent: a, workspace: w, remember: remember)) }
        if opts.demo {
            let r = OpenResult(opened: true, toast: BoardToast(L("Opened in Orca: %@", "\(w.repo)/\(w.name)"), .success), lastReveal: "demo", activate: false)
            say(r.toast); return r
        }
        guard let o = opener() else {
            let r = OpenResult(opened: false, toast: BoardToast(L("Orca CLI not found"), .danger), lastReveal: nil, activate: false)
            say(r.toast); return r
        }
        let r = await openAgent(a, in: w, via: o)
        log("open \(w.host)/\(w.name): \(r.opened ? "opened" : "not opened") (\(r.lastReveal ?? "-"))")
        say(r.toast)
        return r
    }

    public func rename(agentId: String, title: String) async throws -> Bool {
        guard let (a, w) = findAgent(id: agentId, in: inputs.snapshot) else { throw IntentError.notFound("No agent with this id on the board.") }
        let current = inputs.pendingTitles[a.id]?.title ?? a.title
        switch ViewModels.renameAvailability(a, w, opts.demo ? Demo.links : (opts.links?.all ?? [])) {
        case .available: break
        case let other: throw IntentError("unavailable", renameHelp(other))
        }
        let req: RenameRequest
        switch commitRename(RenameDraft(agentId: a.id, text: title), sessionId: a.orcaSessionId, current: current, now: Self.clock) {
        case .refused(let t): say(t); throw IntentError("bad_request", t.text)
        case .unchanged: return false
        case .send(let r, let pending): req = r; inputs.pendingTitles[a.id] = pending; changed()
        }
        if opts.demo {
            demoTitles[a.id] = req.optimisticTitle; inputs.pendingTitles[a.id] = nil
            await refresh(only: [w.host]); return true
        }
        guard let links = opts.links else { throw IntentError("unavailable", RenameFailure.notConnected.text) }
        do {
            try await links.rename(label: w.host, req)
            log("renamed a chat on \(w.host)")
            await refresh(only: [w.host])
            return true
        } catch {
            inputs.pendingTitles[a.id] = nil
            changed()
            let f: RenameFailure
            switch error {
            case LinkManager.RenameError.notConnected: f = .notConnected
            case LinkManager.RenameError.notApplied: f = .notApplied
            default: f = .other(HostLink.short(error))
            }
            say(f.text, .danger)
            throw IntentError("failed", f.text)
        }
    }

    /// `quiet`: no toast (the phone's chat marks itself read on open; toasts go to every browser). The reply stays.
    public func markRead(workspaceId: String, quiet: Bool = false) async throws {
        guard let w = inputs.snapshot.workspaces.first(where: { $0.id == workspaceId }) else { throw IntentError.notFound("No workspace with this id on the board.") }
        if opts.demo { if !quiet { say(L("Marked %@ read", "\(w.repo)/\(w.name)"), .success) }; return }
        guard w.selector != nil, let run = cli() else { throw IntentError("unavailable", L("Orca CLI not found")) }
        let r = await markWorkspaceRead(w, cli: run, via: opener())
        if !quiet { say(r.toast) }
        await refresh()
        if r.toast.tone == .danger { throw IntentError("failed", r.toast.text) }
    }

    /// A switcher row's agent and workspace, by its key.
    func target(switcherKey key: String) -> (BoardAgent?, BoardWorkspace)? {
        let snap = inputs.snapshot
        if key.hasPrefix("agent:") { return findAgent(switcherKey: key, in: snap).map { ($0.0, $0.1) } }
        if key.hasPrefix("ws:") {
            let id = String(key.dropFirst(3))
            return snap.workspaces.first { $0.id == id }.map { (latestOf($0), $0) }
        }
        if key.hasPrefix("project:") {
            let rest = key.dropFirst("project:".count)
            guard let bar = rest.firstIndex(of: "|") else { return nil }
            let host = String(rest[..<bar]), project = String(rest[rest.index(after: bar)...])
            let ws = snap.workspaces.filter { $0.host == host && $0.project == project }
            return (ws.first { $0.isMain } ?? ws.first).map { (latestOf($0), $0) }
        }
        return nil
    }

    // MARK: Machines

    func login(for s: LinkStatus) -> String? {
        if s.isLocal { return nil }
        let v = prefs.pairLogins[s.key]?.trimmingCharacters(in: .whitespaces) ?? ""
        return v.isEmpty ? s.address.map { "\(NSUserName())@\($0)" } : v
    }

    func pairingRunner() throws -> PairingRunner {
        if opts.demo { throw IntentError("unavailable", "Demo data: nothing to pair.") }
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else { throw IntentError("unavailable", L("Orca CLI not found")) }
        return PairingRunner(cli: CliRunner(command: cmd, limit: 2))
    }

    public func pair(key: String) async throws -> [String: WireValue] {
        guard let links = opts.links, let s = links.status(key) else { throw IntentError.notFound("No machine with this key.") }
        guard !inputs.busy.contains(key) else { throw IntentError("busy", "This machine is already pairing.") }
        inputs.busy.insert(key); inputs.notes[key] = nil; changed()
        defer { inputs.busy.remove(key); changed() }
        do {
            let out = try await links.pair(key, runner: try pairingRunner(), sshLogin: login(for: s))
            let device = String((out.deviceId ?? "-").prefix(8))
            let route: String
            switch out.route {
            case .ssh(let l): route = "ssh"; inputs.notes[key] = .init(L("Paired over SSH as %@: this computer is device %@ on %@.", l, device, out.label), .success)
            case .environment: route = "environment"; inputs.notes[key] = .init(L("Paired: this computer is device %@ on %@.", device, out.label), .success)
            case .local: route = "local"; inputs.notes[key] = .init(L("Paired: this computer is device %@ on %@.", device, out.label), .success)
            }
            log("paired \(out.label) (device \(device), \(route))")
            return ["label": .string(out.label), "device": .string(device), "route": .string(route)]
        } catch let e as IntentError {
            throw e
        } catch {
            let why = PairingRunner.scrub(String(describing: error))
            inputs.notes[key] = .init(L("Could not pair %@: %@", s.label, why), .danger)
            log("pairing \(s.label) failed: \(why)")
            throw IntentError("failed", why)
        }
    }

    public func unpair(key: String) async throws -> [String: WireValue] {
        guard let links = opts.links, let s = links.status(key) else { throw IntentError.notFound("No machine with this key.") }
        guard !inputs.busy.contains(key) else { throw IntentError("busy", "This machine is already pairing.") }
        inputs.busy.insert(key); inputs.notes[key] = nil; changed()
        defer { inputs.busy.remove(key); changed() }
        let out = await links.unpair(key, runner: try pairingRunner(), sshLogin: login(for: s))
        let device = String((out.deviceId ?? "-").prefix(8))
        if let e = out.revokeError {
            inputs.notes[key] = .init(L("Unpaired here, but %@ still lists device %@ (%@). Revoke it there with orca pair revoke.", s.label, device, PairingRunner.scrub(e)), .warning)
        } else {
            inputs.notes[key] = .init(L("Unpaired: device %@ revoked on %@. The board reads it through the CLI.", device, s.label), .info)
        }
        log("unpaired \(s.label) (device \(device))")
        Task { await refresh(only: [s.label]) }
        var r: [String: WireValue] = ["label": .string(s.label), "device": .string(device)]
        if let e = out.revokeError { r["revokeError"] = .string(PairingRunner.scrub(e)) }
        return r
    }

    /// Adds a machine this computer's Orca does not know: an access link from its Orca over SSH, saved with
    /// `orca environment add`, then its OrcaLink paired. The link never leaves memory.
    public func addMachine(name: String, login: String, address: String?) async throws -> [String: WireValue] {
        let name = name.trimmingCharacters(in: .whitespaces), login = login.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, login.contains("@") else { throw IntentError.bad("machines.add needs a name and a user@host login.") }
        let busyKey = "add:" + name
        guard !inputs.busy.contains(busyKey) else { throw IntentError("busy", "This machine is already being added.") }
        inputs.busy.insert(busyKey); changed()
        defer { inputs.busy.remove(busyKey); changed() }
        let runner = try pairingRunner()
        guard let cmd = OrcaCLI.resolve(override: prefs.cliPath) else { throw IntentError("unavailable", L("Orca CLI not found")) }
        let host = (address?.isEmpty ?? true) ? PairingRunner.hostOf(login: login) : address!
        let known = hostsFromEnvironments(envJSON).contains { $0.label == name }
        if !known {
            let link: String
            do { link = try await runner.offer(sshLogin: login, address: host) } catch {
                throw IntentError("failed", PairingRunner.scrub(String(describing: error)))
            }
            let r = await CliRunner(command: cmd, limit: 1).run(["environment", "add", "--name", name, "--pairing-code", link], timeout: 60)
            if let e = r.error { throw IntentError("failed", "orca environment add: \(PairingRunner.scrub(e))") }
            log("added the Orca environment \(name) (\(host))")
        }
        cache.envs = nil
        await refresh()
        guard let s = opts.links?.all.first(where: { $0.label == name }) else {
            throw IntentError("failed", "\(name) was saved but the board does not list it yet.")
        }
        updatePrefs { $0.pairLogins[s.key] = login }
        var out = try await pair(key: s.key)
        out["key"] = .string(s.key)
        return out
    }
}
