import Foundation

/// A finished child process: exit status (-1 when it could not start or timed out) and its output.
public struct ShellResult: Sendable, Equatable {
    public var status: Int32
    public var stdout: String
    public var stderr: String
    public init(status: Int32, stdout: String, stderr: String) { self.status = status; self.stdout = stdout; self.stderr = stderr }
    public var ok: Bool { status == 0 }
}

/// Runs a program (`gh`, `ssh`, `/bin/sh`) with arguments and optional standard input, with a timeout.
/// Blocking: call it from a detached task.
public enum Shell {
    public static func run(_ executable: String, _ args: [String], stdin: String? = nil, timeout: TimeInterval = 20,
                           environment: [String: String]? = nil) -> ShellResult {
        let p = Process()
#if os(Linux)
        let (executable, args) = HostSpawn.command(executable, args)
#endif
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        var env = environment ?? ProcessInfo.processInfo.environment
        // An app started from Finder has a short PATH; gh, git and ssh live in these.
        env["PATH"] = (["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"] + [env["PATH"] ?? ""])
            .filter { !$0.isEmpty }.joined(separator: ":")
        p.environment = env
        let out = Pipe(), err = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = stdin == nil ? FileHandle.nullDevice : inp
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        do { try p.run() } catch { return ShellResult(status: -1, stdout: "", stderr: error.localizedDescription) }
        if let stdin {
            let h = inp.fileHandleForWriting
            DispatchQueue.global().async { try? h.write(contentsOf: Data(stdin.utf8)); try? h.close() }
        }
        group.enter(); DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter(); DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        var timedOut = false
        let timer = DispatchWorkItem { if p.isRunning { timedOut = true; p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        p.waitUntilExit()
        timer.cancel()
        group.wait()
        return ShellResult(status: timedOut ? -1 : p.terminationStatus,
                           stdout: String(decoding: outData, as: UTF8.self),
                           stderr: timedOut ? "timed out" : String(decoding: errData, as: UTF8.self))
    }

    /// The first executable among `candidates`.
    public static func find(_ candidates: [String]) -> String? {
#if os(Linux)
        candidates.first { HostSpawn.isExecutable($0) }
#else
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
#endif
    }
}
