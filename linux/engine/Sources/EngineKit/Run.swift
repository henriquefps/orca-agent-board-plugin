import AgentBoardCore
import AgentBoardLink
import Foundation
import OrcaLink

/// The process: `--version`, `--once` (one snapshot from the real machines), or the protocol on stdio.
public enum EngineMain {
    public static func run(_ args: [String]) async -> Int32 {
        if args.contains("--version") { print("agent-board-engine \(ENGINE_VERSION) (protocol \(PROTOCOL_VERSION))"); return 0 }
        let paths = XDGPaths()
        EngineLog.shared.open(paths.logFile)
        StringsFile.install(StringsFile.table(language: StringsFile.language(), directory: StringsFile.directory()))
        var opts = Engine.Options()
        opts.paths = paths
        let env = ProcessInfo.processInfo.environment
        opts.demo = args.contains("--demo") || env["AGENT_BOARD_DEMO"] == "1"
        // `AGENT_BOARD_NO_LINK=1` (checks only): every machine through the CLI.
        opts.links = env["AGENT_BOARD_NO_LINK"] == "1" || opts.demo ? nil : LinkManager()
        let writer = LineWriter()
        // The demo keeps its settings in a file of its own, so it never changes the real ones.
        let storage = FilePrefsStorage(path: opts.demo ? NSTemporaryDirectory() + "agent-board-demo-\(getpid()).json" : paths.settingsFile)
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
        for await line in stdinLines() {
            let go = await MainActor.run { engine.handle(line) }
            if !go { break }
        }
        await MainActor.run { engine.stop() }
        log("agent-board-engine stopped")
        return 0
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

    /// One read of every machine after the paired links had a few seconds to connect, printed as one full `state`
    /// line (the view from `--view`, else the default view). A summary goes to stderr.
    static func once(_ engine: Engine, args: [String], writer: LineWriter) async -> Int32 {
        let view = args.firstIndex(of: "--view").flatMap { i in i + 1 < args.count ? ViewName(rawValue: args[i + 1]) : nil }
        let wait = args.firstIndex(of: "--wait").flatMap { i in i + 1 < args.count ? Double(args[i + 1]) : nil } ?? 10
        await MainActor.run { engine.start() }
        // A first read lists the machines (and starts their links); then wait for the paired ones to connect.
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
