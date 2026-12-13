#if os(Linux)
import Foundation

/// Inside a Flatpak sandbox (`/.flatpak-info`) the host's tools (the Orca CLI, `ssh`, `gh`, `git`, `sqlite3`) are not
/// in the sandbox: they run on the host through `flatpak-spawn --host`. Outside a sandbox nothing changes.
public enum HostSpawn {
    public static let sandboxed = FileManager.default.fileExists(atPath: "/.flatpak-info")

    /// The executable and arguments that run `executable` on the host.
    public static func command(_ executable: String, _ args: [String]) -> (String, [String]) {
        sandboxed ? ("/usr/bin/flatpak-spawn", ["--host", executable] + args) : (executable, args)
    }

    /// Whether `path` is an executable file on the host (the sandbox sees only part of the host's files).
    public static func isExecutable(_ path: String) -> Bool {
        if FileManager.default.isExecutableFile(atPath: path) { return true }
        guard sandboxed else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/flatpak-spawn")
        p.arguments = ["--host", "test", "-x", path]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// The host's `$XDG_CONFIG_HOME` (a sandbox has its own; Flatpak passes the host's as `HOST_XDG_CONFIG_HOME`).
    public static var configDir: String {
        let env = ProcessInfo.processInfo.environment
        let xdg = (sandboxed ? env["HOST_XDG_CONFIG_HOME"] : env["XDG_CONFIG_HOME"]) ?? ""
        return xdg.hasPrefix("/") ? xdg : "\(NSHomeDirectory())/.config"
    }
}
#endif
