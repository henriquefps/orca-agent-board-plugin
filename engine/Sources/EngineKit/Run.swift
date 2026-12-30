import AgentBoardCore
import AgentBoardLink
import Foundation
import NIOCore
import OrcaLink

/// The `Server` the engine's `send` routes to, set once it exists.
final class ServerBox: @unchecked Sendable { @MainActor var server: Server?; @MainActor var demoService: DemoTaskService? }

/// The process: `--version`, `--once` (one snapshot from the real machines), or the protocol on stdio.
public enum EngineMain {
    public static func run(_ args: [String]) async -> Int32 {
        if args.contains("--version") { print("agent-board-engine \(ENGINE_VERSION) (protocol \(PROTOCOL_VERSION))"); return 0 }
        if let i = args.firstIndex(of: "--check-app") { return checkApp(i + 1 < args.count ? args[i + 1] : "") }
        let paths = EnginePaths()
        EngineLog.shared.open(paths.logFile)
        StringsFile.install(StringsFile.table(language: StringsFile.language(), directory: StringsFile.directory()))
        var opts = Engine.Options()
        opts.paths = paths
        let env = ProcessInfo.processInfo.environment
        opts.demo = args.contains("--demo") || env["AGENT_BOARD_DEMO"] == "1"
        // `AGENT_BOARD_NO_LINK=1` (checks only): every machine through the CLI.
        opts.links = env["AGENT_BOARD_NO_LINK"] == "1" || opts.demo ? nil : LinkManager(store: CredentialStore(service: "dev.hfps.\(Platform.name).link"), options: .init(clientCapabilities: ClientCapabilities.chat))
        let writer = LineWriter()
        let storage = settings(demo: opts.demo, paths, writes: nil)
        if args.contains("--fcm-account") { return fcmAccount() }
        if let i = args.firstIndex(of: "--silence") {
            guard let done = await Silence(file: silenceFile(paths)).command(i + 1 < args.count ? args[i + 1] : "") else {
                FileHandle.standardError.write(Data("agent-board-engine: usage: --silence <HH:MM>|off\n".utf8))
                return 2
            }
            print(done)
            return 0
        }
        if args.contains("--push-notice") { return await pushNotice(args: args, paths: paths) }
        if let i = args.firstIndex(of: "--serve") {
            return await serve(args: args, portArg: i + 1 < args.count ? args[i + 1] : "", opts: opts, paths: paths)
        }
        if args.contains("--tasks-import") { return await tasksImport(args: args, paths: paths) }
        if args.contains("--tasks-prompts") { return await tasksPrompts(args: args, paths: paths) }
        if args.contains("--tasks-dry-run") {
            opts.poll = false
            let engine = await Engine(storage: storage, send: { _ in }, options: opts)
            return await tasksDryRun(engine, args: args)
        }
        if args.contains("--once") {
            // Only the final snapshot goes to stdout.
            opts.poll = false
            let engine = await Engine(storage: storage, send: { _ in }, options: opts)
            return await once(engine, args: args, writer: writer)
        }
        let engine = await Engine(storage: storage, send: writer.write, options: opts)

        log("agent-board-engine \(ENGINE_VERSION) started (protocol \(PROTOCOL_VERSION), strings \(StringsFile.directory() ?? "none"))")
        await MainActor.run {
            writer.write(engine.hello())
            engine.start()
            engine.emit(full: true)
        }
        // A phone files a project or bot through the other engine (`--serve`).
        if !opts.demo { onChange(of: storage) { engine.reloadProfiles() } }
        for await line in stdinLines() {
            let go = await MainActor.run { engine.handle(line) }
            if !go { break }
        }
        await MainActor.run { engine.stop() }
        log("agent-board-engine stopped")
        return 0
    }

    /// `--push-notice --title <t> --body <b> [--url <https url>]`: one Web Push to every subscribed phone (the
    /// `--serve` engine's subscriptions and key), then exit; no board starts. 0 when at least one phone's push service
    /// took it, or when notifications are silenced (nothing is sent).
    static func pushNotice(args: [String], paths: EnginePaths) async -> Int32 {
        func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        func fail(_ s: String) -> Int32 { FileHandle.standardError.write(Data("agent-board-engine: \(s)\n".utf8)); return 2 }
        guard let title = value("--title"), !title.isEmpty, let body = value("--body") else {
            return fail("usage: --push-notice --title <title> --body <body> [--url <https url>]")
        }
        let url = value("--url")
        if let url, !(URL(string: url)?.scheme?.lowercased() == "https") { return fail("--url must be an https link") }
        EngineLog.shared.open(paths.serveLog)
        if await Silence(file: silenceFile(paths)).end != nil {
            log("push: notice held back, notifications are silenced")
            print("held back: notifications are silenced")
            return 0
        }
        let file = PushSubscriberFile(path: "\(paths.config)/push-subscriptions.json")
        let android = await AndroidCenter(sender: fcmSender(demo: false, env: [:]), file: androidFile(paths))
        let browsers = file.load().count, total = await browsers + android.devices.count
        guard total > 0 else { return fail("no phone is subscribed (Settings › Notifications on the phone)") }
        var sent = await android.notice(title: title, body: body, url: url)
        if browsers > 0 {
            let vapid: VAPID
            do { vapid = try PushKeys.load() } catch { return fail("no Web Push key in \(Platform.keyStore): \(error)") }
            sent += await PushCenter(vapid: vapid, file: file).notice(title: title, body: body, url: url)
        }
        log("push: notice sent to \(sent) of \(total) phones")
        print("sent to \(sent) of \(total) phones")
        return sent > 0 ? 0 : 1
    }

    static func silenceFile(_ paths: EnginePaths) -> String { "\(paths.config)/silence.json" }
    static func androidFile(_ paths: EnginePaths) -> String { "\(paths.config)/android-devices.json" }

    /// `--fcm-account`: the Firebase service account's JSON key from stdin into the keyring, once; nothing is printed
    /// from it. The service reads it when it starts.
    static func fcmAccount() -> Int32 {
        func fail(_ s: String) -> Int32 { FileHandle.standardError.write(Data("agent-board-engine: \(s)\n".utf8)); return 2 }
        let json = FileHandle.standardInput.readDataToEndOfFile()
        guard FCMAccount(json: json) != nil else { return fail("stdin is not a Firebase service account's JSON key") }
        do { try FCMAccount.save(json) } catch { return fail("not saved: \(error)") }
        print("saved in \(Platform.keyStore); restart the service: \(Platform.restart)")
        return 0
    }

    /// The Android app's sender: the keyring's Firebase account, or for the demo the file `$FCM_SERVICE_ACCOUNT`
    /// names (never the keyring) and `$AGENT_BOARD_FCM_URL`, a stand-in for Firebase on this computer.
    @MainActor
    static func fcmSender(demo: Bool, env: [String: String]) -> FCMSender? {
        if demo {
            let base = env["AGENT_BOARD_FCM_URL"]
            guard let path = env["FCM_SERVICE_ACCOUNT"], let json = FileManager.default.contents(atPath: path),
                  let a = FCMAccount(json: json, local: base != nil) else { return nil }
            return base.map { FCMSender(account: a, base: $0) } ?? FCMSender(account: a)
        }
        do {
            if let a = try FCMAccount.load() { return FCMSender(account: a) }
            log("android: notifications off, no Firebase account (agent-board-engine --fcm-account)")
        } catch { log("android: notifications off, no answer from \(Platform.keyStore) (\(error))") }
        return nil
    }

    /// `--serve <port>`: the board for a phone on 127.0.0.1 (docs/phone.md). The owner's Tailscale login comes from
    /// `$AGENT_BOARD_OWNER`; of the settings file only the profiles are written.
    static func serve(args: [String], portArg: String, opts: Engine.Options, paths: EnginePaths) async -> Int32 {
        let env = ProcessInfo.processInfo.environment
        func fail(_ s: String) -> Int32 { FileHandle.standardError.write(Data("agent-board-engine: \(s)\n".utf8)); return 2 }
        guard let port = Int(portArg), (1...65535).contains(port) else { return fail("--serve needs a port") }
        let owner = (env["AGENT_BOARD_OWNER"] ?? "").trimmingCharacters(in: .whitespaces)
        guard !owner.isEmpty else { return fail("set AGENT_BOARD_OWNER to your Tailscale login (tailscale status --json, User)") }
        let webArg = args.firstIndex(of: "--web").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        guard let web = webArg ?? Site.webDirectory() else { return fail("the PWA's folder (web/) was not found; pass --web <dir>") }
        EngineLog.shared.open(paths.serveLog)
        #if os(macOS)
        // Under launchd stderr is a file nothing trims: it keeps only what fails before this log.
        EngineLog.shared.toStderr = isatty(2) == 1
        #endif
        let lang = StringsFile.language()
        let strings = (try? JSONSerialization.data(withJSONObject: ["locale": lang, "strings": StringsFile.table(language: lang, directory: StringsFile.directory())],
                                                   options: [.sortedKeys])) ?? Data("{}".utf8)
        let storage = settings(demo: opts.demo, paths, writes: opts.demo ? [] : [PrefKey.profiles])
        let box = ServerBox()
        let engine = await Engine(storage: storage, send: { line in Task { @MainActor in box.server?.route(line) } }, options: opts)
        var site = Site(owner: owner, webDir: web, avatarDir: paths.avatarDir, strings: strings)
        // Notifications: the demo uses a throwaway key and file, never the keyring or the real subscriptions. A demo
        // installed under a name of its own keeps a key under that name.
        let vapid: VAPID?
        if opts.demo, Platform.name == "agent-board" { vapid = VAPID() } else {
            do { vapid = try PushKeys.load() } catch { vapid = nil; log("push: off, no Web Push key (\(error))") }
        }
        let pushFile = opts.demo ? NSTemporaryDirectory() + "agent-board-demo-push-\(getpid()).json" : "\(paths.config)/push-subscriptions.json"
        let push = await PushCenter(vapid: vapid, file: PushSubscriberFile(path: pushFile), silence: Silence(file: opts.demo ? nil : silenceFile(paths)))
        site.api = { method, path, body in await push.handle(method: method, path: path, body: body) }
        let android = await AndroidCenter(sender: fcmSender(demo: opts.demo, env: env),
                                          file: opts.demo ? NSTemporaryDirectory() + "agent-board-demo-android-\(getpid()).json" : androidFile(paths))
        // The app's files beside the PWA's (linux/install.sh, mac/install-server.sh), or `$AGENT_BOARD_ANDROID`.
        site.androidDir = env["AGENT_BOARD_ANDROID"] ?? (web as NSString).deletingLastPathComponent + "/android"
        let demo = opts.demo
        site.android = { path, headers, body in
            if demo, path == "/android/demo", let tasks = await box.demoService, let done = await Demo.serve(body, tasks, box.server?.taskService) { return done }
            if demo, path == "/android/demo", let inbox = await box.server?.inbox { return await Demo.live(body, engine: engine, inbox: inbox, android: android) }
            return await android.handle(path: path, headers: headers, body: body)
        }
        let webHash: @Sendable () -> String = { [site] in site.webHash() }
        let server = await MainActor.run { () -> Server in
            let s = Server(engine: engine)
            s.webHash = webHash
            box.server = s
            engine.inputs.mobileLinks = true
            engine.fanout = { [unowned s] full in s.fanout(full: full) }
            // The Inbox: the demo's invented rows (memory only), else the rows kept in the config folder.
            let inbox = opts.demo ? Inbox(store: nil, rows: Inbox.demoRows(Demo.snapshot(now: Engine.clock, titles: [:]), now: Engine.clock))
                : Inbox(store: InboxStore(dir: "\(paths.config)/inbox"))
            inbox.onChange = { [unowned engine] in engine.changed(); android.liveChanged() }
            inbox.readWhole = { [unowned engine] machine, sid in await engine.wholeReply(machine: machine, sessionId: sid) }
            inbox.readTranscript = { [unowned engine] machine, sid in await engine.chatTranscript(machine: machine, sessionId: sid) }
            // The AI analysis: the models the keys in the environment allow (the unit starts the engine through skv).
            if opts.demo { // the demo: the screenshots' counts and a month and a half of invented costs
                inbox.today = (Inbox.day(Engine.clock), 14, 1)
                inbox.costs = InboxCosts(dir: nil, now: Engine.clock, records: InboxCosts.demo(now: Engine.clock))
                inbox.plan = Inbox.demoPlan(Array(inbox.rows.values), now: Engine.clock)
            } else {
                (inbox.classifier, inbox.writer, inbox.missingKeys) = InboxAI.clients()
                log("inbox: \(inbox.on ? "on" : "off"), AI analysis " + (inbox.missingKeys.count == 2 ? "unavailable (no keys)" : "\(inbox.aiSetting ? "on" : "off")"
                    + (inbox.missingKeys.isEmpty ? "" : ", missing \(inbox.missingKeys.joined(separator: ", "))")))
            }
            // The tasks: a task service's when one is configured (`--demo-task-service`: an invented one), and then the ledger is not
            // even made; else the ledger, the demo's invented one (memory only, a reader that answers nothing) or the one kept in the
            // config folder, whose key is the Inbox's.
            let demoService = opts.demo && args.contains("--demo-task-service") ? DemoTaskService.demo(now: Engine.clock) : nil
            let service = demoService.map { TaskService(engine: engine, address: URL(string: "https://tasks.example.com")!, dir: nil, call: $0.call) }
                ?? (opts.demo ? nil : TaskService.configured(env, engine: engine, dir: "\(paths.config)/task-service"))
            s.connectTasks(service) {
                let tasks = Tasks(engine: engine, inbox: inbox, dir: opts.demo ? nil : "\(paths.config)/tasks",
                                  tasks: opts.demo ? Tasks.demo(Demo.snapshot(now: Engine.clock, titles: [:]), now: Engine.clock) : [])
                if opts.demo { tasks.reader = DemoTaskReader(); tasks.judge = DemoPromptJudge(); tasks.setOn(true) } else {
                    tasks.reader = env["ANTHROPIC_API_KEY"].flatMap { $0.isEmpty ? nil : ClaudeTaskReader(key: $0) }
                    tasks.judge = env["TYPESAFE_API_KEY"].flatMap { $0.isEmpty ? nil : JevPromptJudge(key: $0) }
                    log("tasks: \(tasks.on ? "on" : "off")")
                }
                return tasks
            }
            if service != nil { log("tasks: from a task service") }
            service?.start()
            box.demoService = demoService
            inbox.onNote = { [unowned engine] note in push.notify(note, profiles: engine.prefs.profiles) }
            push.opensChat = { [unowned engine] card in engine.phoneChat(cardId: card) }
            s.inbox = inbox
            android.connect(engine, chats: s.chats, inbox: inbox)
            inbox.onBriefed = { android.update($0) }
            push.android = android
            s.push = push
            push.onSilence = { [unowned engine] in engine.changed() }
            // The bots' apps: the demo's in a temporary folder, with what is kept of them.
            // One folder per port, made anew at each start.
            let demoDir = NSTemporaryDirectory() + "agent-board-demo-apps-\(port)"
            if opts.demo { try? FileManager.default.removeItem(atPath: demoDir); Demo.appHome = Demo.writeApp("\(demoDir)/scout"); Demo.writeScreens("\(demoDir)/scout", kept: "\(demoDir)/kept") }
            let skill = URL(fileURLWithPath: web).deletingLastPathComponent().path + "/" + BotSkill.dir
            if opts.demo { Demo.libraryHome = Demo.writeLibrary("\(demoDir)/shelf", example: "\(skill)/example-page"); Demo.libraryHome.map { Demo.writeLibraryScreens($0, kept: "\(demoDir)/kept") } }
            let apps = BotApps(engine: engine, dir: opts.demo ? "\(demoDir)/kept" : "\(paths.config)/bot-apps")
            apps.onChange = { [unowned engine] in engine.changed() }
            if opts.demo { // its Build server's bot, whose computer is away
                Demo.keepAwayApp("\(demoDir)/plants", kept: "\(demoDir)/kept")
                let port = apps.port
                apps.port = { $0 == "Build server" ? nil : await port($0) }
                apps.grace = 0
            } else {
                apps.skill = BotSkill(skill)
                if apps.skill == nil { log("bot apps: the skill was not found beside the web app, so bots' copies are left alone") }
            }
            apps.connect(push)
            s.apps = apps
            // The clock starts and ends a silence: looked at each second, and the phones hear of it. The apps' files and countdowns too.
            Task { @MainActor in
                while true { push.checkSilence(); apps.tick(); try? await Task.sleep(nanoseconds: 1_000_000_000) }
            }
            engine.onSent = { [unowned inbox] card in inbox.sent(cardId: card, now: Engine.clock) }
            engine.onSnapshot = { [unowned s, unowned engine] snap in
                let notes = opts.demo ? [] : inbox.observe(snap, now: Engine.clock).notes
                apps.observe(snap)
                push.observe(snap, profiles: engine.prefs.profiles, inbox: notes)
                apps.rest(snap)
                if opts.demo { s.tasks?.place(snap); s.tasks?.promptsChanged() } else { s.tasks?.observe(snap) }
                s.chats.boardChanged()
            }
            engine.start()
            return s
        }
        let channel: Channel
        do { channel = try await server.listen(host: "127.0.0.1", port: port, site: site) } catch {
            return fail("can't listen on 127.0.0.1:\(port): \(error)")
        }
        log("agent-board-engine \(ENGINE_VERSION) serving on 127.0.0.1:\(port) (web \(web))")
        // This computer's app saves the shared settings (profiles, card elements, machines): read them again when they change.
        if !opts.demo {
            onChange(of: storage) {
                engine.reloadShared(BoardPrefs.load(Platform.settings(paths, writes: [])))
                log("serve: settings reloaded")
            }
        }
        try? await channel.closeFuture.get()
        return 0
    }

    /// The shared settings; the demo's are a file of its own, so it never changes the real ones.
    static func settings(demo: Bool, _ paths: EnginePaths, writes: Set<String>?) -> SharedPrefs {
        demo ? FilePrefsStorage(path: NSTemporaryDirectory() + "agent-board-demo-\(getpid()).json", writes: writes) : Platform.settings(paths, writes: writes)
    }

    /// Runs `then` each time the settings were saved, within a second.
    static func onChange(of settings: SharedPrefs, _ then: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            var stamp = settings.stamp
            while true {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                let now = settings.stamp
                if now != stamp { stamp = now; then() }
            }
        }
    }

    /// Lines from stdin, read on their own thread with read(2) (not stdio: `exit` flushes stdio and would wait for a
    /// `readLine` blocked on stdin's lock); the stream ends when stdin closes.
    static func stdinLines() -> AsyncStream<String> {
        AsyncStream { cont in
            let t = Thread {
                var pending = Data()
                var buf = [UInt8](repeating: 0, count: 64 * 1024)
                while true {
                    let n = read(0, &buf, buf.count)
                    if n < 0 && errno == EINTR { continue }
                    if n <= 0 { break }
                    pending.append(buf, count: n)
                    while let nl = pending.firstIndex(of: 0x0A) {
                        cont.yield(String(decoding: pending[pending.startIndex..<nl], as: UTF8.self))
                        pending = Data(pending[pending.index(after: nl)...])
                    }
                }
                if !pending.isEmpty { cont.yield(String(decoding: pending, as: UTF8.self)) }
                cont.finish()
            }
            t.start()
        }
    }

    /// A first read lists the machines (and starts their links); then waits for the paired ones to connect and reads again.
    static func settleLinks(_ engine: Engine, wait: Double) async {
        await MainActor.run { engine.start() }
        await engine.refresh()
        let t0 = Date()
        while Date().timeIntervalSince(t0) < wait {
            let pending = await MainActor.run { engine.opts.links?.all.contains { s in
                if case .connecting = s.phase { return true }
                return false
            } ?? false }
            if !pending { break }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        await engine.refresh()
    }

    /// One read of every machine after the paired links had a few seconds to connect, printed as one full `state`
    /// line (the view from `--view`, else the default view). A summary goes to stderr.
    static func once(_ engine: Engine, args: [String], writer: LineWriter) async -> Int32 {
        let view = args.firstIndex(of: "--view").flatMap { i in i + 1 < args.count ? ViewName(rawValue: args[i + 1]) : nil }
        let wait = args.firstIndex(of: "--wait").flatMap { i in i + 1 < args.count ? Double(args[i + 1]) : nil } ?? 10
        await settleLinks(engine, wait: wait)
        await engine.refreshPullRequests()
        let line: String? = await MainActor.run {
            if let view { engine.inputs.view = view }
            if engine.inputs.view == .runs { return nil }
            return engine.emit(full: true)
        }
        var out = line
        if out == nil {
            await engine.refreshRuns()
            out = await MainActor.run { engine.emit(full: true) }
        }
        let final = out
        if let final { writer.write(final) }
        let summary = await MainActor.run { engine.summary(bytes: final?.utf8.count ?? 0) }
        FileHandle.standardError.write(Data(summary.utf8))
        await MainActor.run { engine.stop() }
        return 0
    }
}

extension Engine {
    /// `--once`'s stderr summary: counts, needs-you, machines, size.
    func summary(bytes: Int) -> String {
        let s = inputs.snapshot, f = family(s.workspaces)
        let c = filterCounts(s, f, BoardQuery())
        var lines = [
            "agents \(s.workspaces.reduce(0) { $0 + $1.agents.count }) · workspaces \(s.workspaces.count) · needs you \(needsMeCount(s)) · running \(c.running) · unread \(c.unread)",
            "read in \(s.tookMs) ms · state \(bytes) bytes",
        ]
        let links = opts.links?.all ?? []
        for h in s.health {
            let st = links.first { $0.label == h.host }
            let n = s.workspaces.filter { $0.host == h.host }
            lines.append("  \(h.host): \(h.state.rawValue)\(h.via.map { " via \($0.rawValue)" } ?? "") · link \(st.map { ViewModels.phase($0.phase) } ?? "-") · \(n.count) workspaces, \(n.reduce(0) { $0 + $1.agents.count }) agents\(h.lastError.map { " · \($0)" } ?? "")")
        }
        for e in inputs.hiddenEnvironments { lines.append("  hidden: \(e) (orcad SSH runtime)") }
        return lines.joined(separator: "\n") + "\n"
    }
}
