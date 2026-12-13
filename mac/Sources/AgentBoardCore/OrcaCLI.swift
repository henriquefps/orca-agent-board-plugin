import Foundation

/// Finding and running the Orca CLI (`orca … --json`). It works from outside Orca.
public enum OrcaCLI {
#if os(Linux)
    /// Orca's AppImage writes this shim when it registers its CLI; it execs the CLI inside the running AppImage's mount.
    /// Never a bare `orca` from the PATH: on Linux that can be the screen reader.
    public static var defaultPath: String { "\(configDir)/orca/linux-orca-cli-shim/orca" }
    static var installPaths: [String] { [defaultPath, "/usr/local/bin/orca"] }
    /// Electron's userData: `$XDG_CONFIG_HOME/orca` (`~/.config/orca`), where `orca-runtime.json` lives.
    public static var userDataDir: String { "\(configDir)/orca" }
    static var configDir: String { HostSpawn.configDir }
#else
    public static let defaultPath = "/Applications/Orca.app/Contents/Resources/bin/orca"
    static var installPaths: [String] { [defaultPath, "\(NSHomeDirectory())/Applications/Orca.app/Contents/Resources/bin/orca"] }
    public static var userDataDir: String { "\(NSHomeDirectory())/Library/Application Support/orca" }
#endif

    /// The override when it is an executable file, else the usual install places.
    public static func resolve(override: String = "") -> String? {
        let candidates = ([override.trimmingCharacters(in: .whitespaces)] + installPaths).filter { !$0.isEmpty }
#if os(Linux)
        return candidates.first { HostSpawn.isExecutable($0) }
#else
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
#endif
    }
}

public enum CliAnswer: Sendable {
    case result(JSON)
    case failure(String)
    public var json: JSON? { if case .result(let j) = self { return j } else { return nil } }
    public var error: String? { if case .failure(let e) = self { return e } else { return nil } }
}

extension JSON { public static let null = JSON(nil) }

/// Runs the CLI as a child process, at most `limit` at once (each is a short-lived Orca process).
public final class CliRunner: @unchecked Sendable {
    public typealias Fake = @Sendable ([String]) async -> CliAnswer
    private let command: String
    private let fake: Fake?
    private let gate: AsyncGate

    public init(command: String, limit: Int = 4) { self.command = command; self.fake = nil; self.gate = AsyncGate(limit) }
    /// The executable it runs ("" for a fake).
    public var commandPath: String { command }
    /// Test seam.
    public init(fake: @escaping Fake) { self.command = ""; self.fake = fake; self.gate = AsyncGate(8) }

    public func run(_ args: [String], timeout: TimeInterval = 30) async -> CliAnswer {
        if let fake { return await fake(args) }
        await gate.enter()
        defer { Task { await gate.leave() } }
        let command = self.command
        return await Task.detached { Self.execute(command, args + ["--json"], timeout: timeout) }.value
    }

    /// The raw answer (for commands whose error code and data matter, such as `agent send`). `gated: false` runs
    /// outside the limit, for long waits (`agent wait`) that must not hold up the board's polling.
    public func runRaw(_ args: [String], timeout: TimeInterval = 30, gated: Bool = true) async -> CliRaw {
        if fake != nil { return CliRaw(stdout: Data(), stderr: Data("fake runner".utf8), timedOut: false) }
        if gated { await gate.enter() }
        defer { if gated { Task { await gate.leave() } } }
        let command = self.command
        return await Task.detached { Self.executeRaw(command, args + ["--json"], timeout: timeout) }.value
    }

    static func execute(_ command: String, _ args: [String], timeout: TimeInterval) -> CliAnswer {
        let r = executeRaw(command, args, timeout: timeout)
        if let e = r.startError { return .failure(e) }
        if r.timedOut { return .failure("timed out") }
        return parseAnswer(stdout: r.stdout, stderr: r.stderr)
    }

    static func executeRaw(_ command: String, _ args: [String], timeout: TimeInterval) -> CliRaw {
        let p = Process()
#if os(Linux)
        let (command, args) = HostSpawn.command(command, args)
#endif
        p.executableURL = URL(fileURLWithPath: command)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "ELECTRON_RUN_AS_NODE")
        env.removeValue(forKey: "NODE_OPTIONS")
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        do { try p.run() } catch {
            let why = "could not start the Orca CLI: \(error.localizedDescription)"
            return CliRaw(stdout: Data(), stderr: Data(why.utf8), timedOut: false, startError: why)
        }
        group.enter(); DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter(); DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        let killed = Flag()
        let timer = DispatchWorkItem { if p.isRunning { killed.set(); p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        p.waitUntilExit()
        timer.cancel()
        group.wait()
        return CliRaw(stdout: outData, stderr: errData, timedOut: killed.value)
    }

    /// `{ok, result}` / `{ok:false, error:{message}}`, else the stderr text.
    public static func parseAnswer(stdout: Data, stderr: Data) -> CliAnswer {
        if let j = JSON.parse(stdout) {
            if j["ok"].raw as? Bool == false { return .failure(j["error"]["message"].optString ?? "Orca CLI error") }
            return .result(j["result"])
        }
        let text = String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return .failure(text.isEmpty ? "no output" : String(text.prefix(300)))
    }
}

/// A finished CLI run, unparsed.
public struct CliRaw: Sendable {
    public var stdout: Data
    public var stderr: Data
    /// The runner killed it at its timeout.
    public var timedOut: Bool
    /// It could not start at all (nothing ran).
    public var startError: String?
    public init(stdout: Data, stderr: Data, timedOut: Bool, startError: String? = nil) {
        self.stdout = stdout; self.stderr = stderr; self.timedOut = timedOut; self.startError = startError
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    func set() { lock.lock(); on = true; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return on }
}

actor AsyncGate {
    private var running = 0
    private let limit: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []
    init(_ limit: Int) { self.limit = limit }
    func enter() async {
        if running >= limit { await withCheckedContinuation { waiters.append($0) } } else { running += 1 }
    }
    func leave() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }
}

// MARK: Floating workspace chats: not listed by the CLI; their ids are in Orca's session store.

public enum FloatingStore {
    /// The most floating chats the board shows.
    public static let limit = 20
    public static let query = """
    select t.session_id as id
      from agent_session_tabs t join agent_session_records r using(session_id)
      where json_extract(r.record_json,'$.location.workspaceId') = 'global-floating-terminal'
      order by t.position limit \(limit)
    """

    /// Session ids, or nil when it cannot run (no sqlite3, no store, a changed schema): the feature stays quiet.
    public static func read(dbPath: String = "\(OrcaCLI.userDataDir)/agent-session-domain.db") -> [String]? {
        let sqlite = "/usr/bin/sqlite3", args = ["-json", "file:\(dbPath)?mode=ro", query]
#if os(Linux)
        guard FileManager.default.fileExists(atPath: dbPath), HostSpawn.isExecutable(sqlite) else { return nil }
        let (exe, argv) = HostSpawn.command(sqlite, args)
#else
        guard FileManager.default.fileExists(atPath: dbPath), FileManager.default.isExecutableFile(atPath: sqlite) else { return nil }
        let (exe, argv) = (sqlite, args)
#endif
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = argv
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        if data.isEmpty { return [] }
        return JSON.parse(data)?.array.compactMap { $0["id"].optString }
    }
}
