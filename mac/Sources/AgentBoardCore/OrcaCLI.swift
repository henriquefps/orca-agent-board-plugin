import Foundation

/// Finding and running the Orca CLI (`orca … --json`). It works from outside Orca.
public enum OrcaCLI {
    public static let defaultPath = "/Applications/Orca.app/Contents/Resources/bin/orca"

    /// The override when it is an executable file, else the usual install places.
    public static func resolve(override: String = "") -> String? {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let candidates = [override.trimmingCharacters(in: .whitespaces), defaultPath,
                          "\(home)/Applications/Orca.app/Contents/Resources/bin/orca"].filter { !$0.isEmpty }
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    public static var userDataDir: String { "\(NSHomeDirectory())/Library/Application Support/orca" }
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
    /// Test seam.
    public init(fake: @escaping Fake) { self.command = ""; self.fake = fake; self.gate = AsyncGate(8) }

    public func run(_ args: [String], timeout: TimeInterval = 30) async -> CliAnswer {
        if let fake { return await fake(args) }
        await gate.enter()
        defer { Task { await gate.leave() } }
        let command = self.command
        return await Task.detached { Self.execute(command, args + ["--json"], timeout: timeout) }.value
    }

    static func execute(_ command: String, _ args: [String], timeout: TimeInterval) -> CliAnswer {
        let p = Process()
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
        do { try p.run() } catch { return .failure("could not start the Orca CLI: \(error.localizedDescription)") }
        group.enter(); DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter(); DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        p.waitUntilExit()
        timer.cancel()
        group.wait()
        return parseAnswer(stdout: outData, stderr: errData)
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
    public static let query = """
    select t.session_id as id
      from agent_session_tabs t join agent_session_records r using(session_id)
      where json_extract(r.record_json,'$.location.workspaceId') = 'global-floating-terminal'
      order by t.position limit 20
    """

    /// Session ids, or nil when it cannot run (no sqlite3, no store, a changed schema): the feature stays quiet.
    public static func read(dbPath: String = "\(OrcaCLI.userDataDir)/agent-session-domain.db") -> [String]? {
        guard FileManager.default.fileExists(atPath: dbPath), FileManager.default.isExecutableFile(atPath: "/usr/bin/sqlite3") else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        p.arguments = ["-json", "file:\(dbPath)?mode=ro", query]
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
