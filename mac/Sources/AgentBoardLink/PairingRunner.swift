import AgentBoardCore
import Foundation
import OrcaLink

/// Runs `orca pair` (and `pair revoke`) for a host and hands the access link straight to OrcaLink. The CLI's
/// stdout stays in memory: it is never logged, printed or written to disk, and error texts are scrubbed of it.
///
/// This Mac: the local CLI. A paired server: `orca pair --environment <name>` first; servers refuse pairing
/// commands from paired clients ("run this command in a shell on the server"), so then the same command runs in
/// an SSH shell on the server (`ssh -o BatchMode=yes <login> …`), which needs key-based SSH to it.
public struct PairingRunner: Sendable {
    public typealias Raw = @Sendable (_ args: [String]) async -> CliRaw
    public typealias SSH = @Sendable (_ args: [String]) async -> ShellResult

    let cli: Raw
    let ssh: SSH

    public init(cli: CliRunner) {
        self.cli = { args in await cli.runRaw(args, timeout: 45) }
        self.ssh = { args in await Task.detached { Shell.run("/usr/bin/ssh", args, timeout: 45) }.value }
    }

    /// Test seam.
    public init(cli: @escaping Raw, ssh: @escaping SSH) { self.cli = cli; self.ssh = ssh }

    public enum Route: Equatable, Sendable { case local, environment, ssh(String) }

    public struct Answer: Sendable {
        public var stdout: Data
        public var route: Route
    }

    public enum Failure: Error, CustomStringConvertible, Equatable {
        case noLink(String)
        case refused(String)
        case needsSSH(String)
        case ssh(String)
        public var description: String {
            switch self {
            case .noLink(let s), .refused(let s), .ssh(let s): return s
            case .needsSSH(let why): return "\(why) Set an SSH login for this server (user@host) to pair from here."
            }
        }
    }

    /// `orca <args> --json` on the target's host: locally, through `--environment`, or over SSH.
    func run(_ args: [String], on t: LinkTarget, sshLogin: String?) async throws -> Answer {
        if t.isLocal {
            let r = await cli(args)
            if let e = r.startError { throw Failure.refused(e) }
            return Answer(stdout: r.stdout, route: .local)
        }
        let viaEnv = await cli(args + ["--environment", t.host.env])
        if viaEnv.startError == nil, Self.errorOf(viaEnv.stdout) == nil, !viaEnv.stdout.isEmpty {
            return Answer(stdout: viaEnv.stdout, route: .environment)
        }
        let envWhy = Self.errorOf(viaEnv.stdout) ?? viaEnv.startError ?? "no answer"
        guard let login = sshLogin?.trimmingCharacters(in: .whitespaces), !login.isEmpty else { throw Failure.needsSSH(Self.scrub(envWhy)) }
        let detect = await ssh(Self.sshOptions + [login, "echo %OS%"])
        guard detect.ok else { throw Failure.ssh("SSH to \(login) failed: \(Self.scrub(detect.stderr.trimmingCharacters(in: .whitespacesAndNewlines)))") }
        let windows = detect.stdout.contains("Windows_NT")
        let r = await ssh(Self.sshOptions + [login, Self.remoteCommand(args + ["--json"], windows: windows)])
        if r.stdout.isEmpty { throw Failure.ssh("orca on \(login) gave no answer: \(Self.scrub(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)))") }
        return Answer(stdout: Data(r.stdout.utf8), route: .ssh(login))
    }

    /// Pairs the target and saves the credential under its account. Returns the route used and the device id.
    public func pair(_ t: LinkTarget, sshLogin: String?, store: CredentialStore) async throws -> (PairingResult, Route) {
        var args = ["pair"]
        if let a = t.address, !a.isEmpty { args += ["--address", a] }
        let answer = try await run(args, on: t, sshLogin: sshLogin)
        guard let code = Self.extractLink(answer.stdout) else {
            throw Failure.noLink(Self.errorOf(answer.stdout).map(Self.scrub) ?? "orca pair printed no access link")
        }
        let r = try await Pairing.pair(code: code, name: t.account, store: store)
        if let expected = t.runtimeId, let got = r.status.runtimeId, expected != got {
            try? store.delete(t.account)
            throw Failure.refused("The access link pointed at another Orca (runtime \(got.prefix(8))), not \(t.host.label).")
        }
        return (r, answer.route)
    }

    /// An access link from the Orca behind an SSH login, for a machine this computer's Orca does not know yet (it is
    /// then saved with `orca environment add`). `address` is the host the link should dial. The link is a secret:
    /// it is returned, never logged.
    public func offer(sshLogin login: String, address: String) async throws -> String {
        let detect = await ssh(Self.sshOptions + [login, "echo %OS%"])
        guard detect.ok else { throw Failure.ssh("SSH to \(login) failed: \(Self.scrub(detect.stderr.trimmingCharacters(in: .whitespacesAndNewlines)))") }
        let windows = detect.stdout.contains("Windows_NT")
        let r = await ssh(Self.sshOptions + [login, Self.remoteCommand(["pair", "--address", address, "--json"], windows: windows)])
        guard let link = Self.extractLink(Data(r.stdout.utf8)) else {
            throw Failure.noLink("orca pair on \(login) printed no access link: \(Self.noLinkReason(stdout: r.stdout, stderr: r.stderr, status: r.status))")
        }
        return link
    }

    /// The host part of an SSH login (`user@host` → `host`).
    public static func hostOf(login: String) -> String {
        String(login.split(separator: "@").last ?? Substring(login)).trimmingCharacters(in: .whitespaces)
    }

    /// `orca pair revoke <id>` on the target's host.
    public func revoke(_ deviceId: String, on t: LinkTarget, sshLogin: String?) async throws {
        let answer = try await run(["pair", "revoke", deviceId], on: t, sshLogin: sshLogin)
        if let e = Self.errorOf(answer.stdout) { throw Failure.refused(Self.scrub(e)) }
    }

    /// `orca pair devices` on the target's host: (id, name, scope).
    public func devices(on t: LinkTarget, sshLogin: String?) async throws -> [(id: String, name: String, scope: String)] {
        let answer = try await run(["pair", "devices"], on: t, sshLogin: sshLogin)
        guard let j = JSON.parse(answer.stdout) else { throw Failure.refused("no answer") }
        if let e = Self.errorOf(answer.stdout) { throw Failure.refused(Self.scrub(e)) }
        return j["result"]["devices"].array.map { ($0["deviceId"].string, $0["name"].string, $0["scope"].string) }
    }

    // MARK: Pieces

    static let sshOptions = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "StrictHostKeyChecking=accept-new"]

    /// The places Orca's CLI can be on a Linux or macOS server, in the order tried: Orca's own Linux shim, then the
    /// app bundle (system, then per user), then `/usr/local/bin/orca` last (on a Mac it can be a symlink this user
    /// cannot follow, whose script then fails with "Unable to determine Orca.app path").
    public static let remoteCandidates = [
        "$HOME/.config/orca/linux-orca-cli-shim/orca",
        "/Applications/Orca.app/Contents/Resources/bin/orca",
        "$HOME/Applications/Orca.app/Contents/Resources/bin/orca",
        "/usr/local/bin/orca",
    ]

    /// The command an SSH login shell runs. Windows (cmd): `orca` from the PATH (Orca's installer puts orca.cmd
    /// there). Elsewhere never a bare `orca` (on Linux it can be the GNOME screen reader): the first candidate that
    /// is executable and answers `--version` runs the command; one that cannot run is skipped, and when none can,
    /// stderr says why (the last candidate's error).
    public static func remoteCommand(_ args: [String], windows: Bool, candidates: [String] = remoteCandidates) -> String {
        if windows { return (["orca"] + args).joined(separator: " ") }
        let list = candidates.map { "\"\($0)\"" }.joined(separator: " ")
        let script = #"err="Orca CLI not found on this server"; for c in "# + list + #"; do [ -x "$c" ] || continue; if why=$("$c" --version 2>&1 >/dev/null); then exec "$c" "$@"; fi; err="$c cannot run: ${why:-no output}"; done; echo "$err" >&2; exit 127"#
        return (["sh", "-c", script, "orca"] + args).map(shellQuote).joined(separator: " ")
    }

    static func shellQuote(_ s: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
        if !s.isEmpty, s.unicodeScalars.allSatisfy({ safe.contains($0) }) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The first `orca://pair…` string anywhere in the JSON answer.
    public static func extractLink(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return firstLink(obj)
    }

    private static func firstLink(_ v: Any) -> String? {
        if let s = v as? String, s.lowercased().hasPrefix("orca://pair") { return s }
        if let d = v as? [String: Any] { for k in d.keys.sorted() { if let f = firstLink(d[k]!) { return f } } }
        if let a = v as? [Any] { for x in a { if let f = firstLink(x) { return f } } }
        return nil
    }

    /// Why a remote `orca pair` gave no link, never empty: Orca's error, else its stderr, else its output, else the
    /// exit status. Scrubbed of links and tokens.
    static func noLinkReason(stdout: String, stderr: String, status: Int32) -> String {
        if let e = errorOf(Data(stdout.utf8)) { return scrub(e) }
        for t in [stderr, stdout] {
            let line = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { return scrub(line) }
        }
        return "no output (exit status \(status))"
    }

    /// `{ok:false, error:{code, message}}` → the message.
    static func errorOf(_ data: Data) -> String? {
        guard let j = JSON.parse(data), j["ok"].raw as? Bool == false else { return nil }
        return j["error"]["message"].optString ?? j["error"]["code"].optString ?? "error"
    }

    /// Removes anything that looks like an access link or a long token from a text shown to the person.
    public static func scrub(_ s: String) -> String {
        var out = s
        if let re = try? NSRegularExpression(pattern: #"orca://pair\S*"#, options: [.caseInsensitive]) {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "orca://pair…")
        }
        if let re = try? NSRegularExpression(pattern: #"[A-Za-z0-9_\-+/=]{48,}"#) {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "…")
        }
        return String(out.prefix(300))
    }
}
