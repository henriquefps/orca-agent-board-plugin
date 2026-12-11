import Foundation

// "Close merged worktrees": which worktrees can be removed (every linked PR merged, nothing uncommitted), how the
// uncommitted check runs on each host, and the exact `orca worktree rm` call. Pure, apart from the check's runner.

/// What `git status --porcelain` said about a worktree's folder.
public enum DirtyState: Sendable, Equatable {
    case clean
    /// Changed, staged or untracked files (count of porcelain lines).
    case dirty(Int)
    /// It could not be checked; the reason is shown.
    case unknown(String)
}

/// A worktree the sheet lists: `eligible` ones can be closed; the others are shown unchecked and disabled.
public struct CloseRow: Identifiable, Sendable, Equatable {
    public var ws: BoardWorkspace
    public var prNumbers: [Int]
    /// nil: eligible. Otherwise why it cannot be verified now ("can't reach CachyOS over SSH").
    public var blocker: String?
    public var id: String { ws.id }
    public var eligible: Bool { blocker == nil }
    public init(ws: BoardWorkspace, prNumbers: [Int], blocker: String?) { self.ws = ws; self.prNumbers = prNumbers; self.blocker = blocker }
}

/// A worktree whose linked PRs could make it closable: a Git worktree Orca can address, not the main worktree, not a
/// bot's (home or work), with at least one linked PR, every one of them merged.
public func isCloseCandidate(_ w: BoardWorkspace, status: (BoardPr) -> PrStatus?) -> Bool {
    guard !w.isMain, !w.isBot, w.workBot == nil, !w.floating, w.selector != nil, !w.prs.isEmpty, !w.path.isEmpty else { return false }
    return w.prs.allSatisfy { status($0)?.state == .merged }
}

/// The sheet's rows, from the candidates and what the uncommitted check said (by workspace id): clean ones are
/// eligible, dirty ones are left out, unchecked or unknown ones "can't verify". A candidate with a running agent
/// is not offered either (`--force` would stop it). Eligible first, then by project / name.
public func closeRows(_ snap: BoardSnapshot, status: (BoardPr) -> PrStatus?, dirty: [String: DirtyState]) -> [CloseRow] {
    var rows: [CloseRow] = []
    for w in snap.workspaces where isCloseCandidate(w, status: status) {
        let blocker: String?
        if w.agents.contains(where: { $0.state == .working }) {
            blocker = L("an agent is still running")
        } else {
            switch dirty[w.id] {
            case .clean: blocker = nil
            case .dirty: continue
            case .unknown(let why): blocker = why
            case nil: blocker = L("not checked yet")
            }
        }
        rows.append(CloseRow(ws: w, prNumbers: w.prs.map(\.number).sorted(), blocker: blocker))
    }
    func label(_ r: CloseRow) -> String { "\(snap.projects[r.ws.project] ?? r.ws.repo)/\(r.ws.name)".lowercased() }
    return rows.sorted { a, b in a.eligible != b.eligible ? a.eligible : (label(a), a.ws.host) < (label(b), b.ws.host) }
}

// MARK: The uncommitted check

/// A POSIX `sh` script (run with `sh -s`, so the login shell may be fish or zsh) that prints one line per path:
/// `@<index> clean`, `@<index> dirty <count>`, `@<index> missing` (no such folder) or `@<index> error` (not a Git
/// worktree, or git failed). Paths are single-quoted, so spaces and quotes in them are safe.
public func dirtyCheckScript(paths: [String]) -> String {
    var s = """
    PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"; export PATH
    check() {
      if [ ! -d "$2" ]; then echo "@$1 missing"; return; fi
      if out=$(git -C "$2" status --porcelain 2>/dev/null); then
        if [ -z "$out" ]; then echo "@$1 clean"; else echo "@$1 dirty $(printf '%s\\n' "$out" | wc -l | tr -d ' ')"; fi
      else echo "@$1 error"; fi
    }

    """
    for (i, p) in paths.enumerated() { s += "check \(i) \(shellQuote(p))\n" }
    return s
}

public func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

/// Reads `dirtyCheckScript`'s output for `count` paths. A path with no line (the script stopped) is unknown.
public func parseDirtyOutput(_ out: String, count: Int, host: String) -> [DirtyState] {
    var res = [DirtyState](repeating: .unknown(L("could not check %@", host)), count: count)
    for line in out.split(whereSeparator: \.isNewline) {
        let f = line.split(separator: " ").map(String.init)
        guard f.count >= 2, f[0].hasPrefix("@"), let i = Int(f[0].dropFirst()), i >= 0, i < count else { continue }
        switch f[1] {
        case "clean": res[i] = .clean
        case "dirty": res[i] = .dirty(Int(f.count > 2 ? f[2] : "1") ?? 1)
        case "missing": res[i] = .unknown(L("folder not found on %@", host))
        default: res[i] = .unknown(L("not a Git worktree on %@", host))
        }
    }
    return res
}

/// The SSH target of a paired server: the host of its preferred WebSocket endpoint (`ws://100.87.163.92:6768`),
/// reached with the Mac's own SSH keys and user. nil when it has none.
public func sshHostOf(environment e: JSON) -> String? {
    let eps = e["endpoints"].array
    let preferred = e["preferredEndpointId"].optString
    let ep = eps.first { $0["id"].optString == preferred && preferred != nil } ?? eps.first
    guard let s = ep?["endpoint"].optString, let host = URL(string: s)?.host, !host.isEmpty else { return nil }
    return host
}

/// How the check reaches a workspace's folder: this Mac's `sh`, `ssh <host> sh -s`, or not at all (the reason).
public enum DirtyCheckRoute: Sendable, Equatable {
    case local
    case ssh(String)
    case none(String)
}

public func dirtyCheckRoute(_ w: BoardWorkspace) -> DirtyCheckRoute {
    if w.env == "local" || w.environmentId == nil { return .local }
    if isWindowsPath(w.path) { return .none(L("can't check a Windows host (%@)", w.host)) }
    guard let h = w.sshHost else { return .none(L("no SSH address for %@", w.host)) }
    return .ssh(h)
}

func isWindowsPath(_ p: String) -> Bool {
    let c = Array(p)
    return c.count >= 2 && c[1] == ":" && c[0].isLetter
}

/// `ssh` options: never ask anything (no password, no host-key prompt), give up quickly.
public func sshArgs(host: String) -> [String] {
    ["-o", "BatchMode=yes", "-o", "ConnectTimeout=5", "-o", "StrictHostKeyChecking=accept-new", host, "sh", "-s"]
}

/// Runs the check for many workspaces: one `sh` (local) or one `ssh` per host, never one per workspace.
public final class DirtyChecker: @unchecked Sendable {
    public typealias Runner = @Sendable (_ route: DirtyCheckRoute, _ script: String) -> ShellResult
    private let runner: Runner
    public init(runner: Runner? = nil) {
        self.runner = runner ?? { route, script in
            switch route {
            case .local: return Shell.run("/bin/sh", ["-s"], stdin: script, timeout: 30)
            case .ssh(let host): return Shell.run("/usr/bin/ssh", sshArgs(host: host), stdin: script, timeout: 30)
            case .none(let why): return ShellResult(status: -1, stdout: "", stderr: why)
            }
        }
    }

    public func check(_ workspaces: [BoardWorkspace]) -> [String: DirtyState] {
        var out: [String: DirtyState] = [:]
        var groups: [DirtyCheckRoute: [BoardWorkspace]] = [:]
        var order: [DirtyCheckRoute] = []
        for w in workspaces {
            let r = dirtyCheckRoute(w)
            if case .none(let why) = r { out[w.id] = .unknown(why); continue }
            if groups[r] == nil { order.append(r) }
            groups[r, default: []].append(w)
        }
        for r in order {
            let ws = groups[r]!
            let res = runner(r, dirtyCheckScript(paths: ws.map(\.path)))
            let host = ws[0].host
            if res.status == 255, case .ssh = r {
                for w in ws { out[w.id] = .unknown(L("can't reach %@ over SSH", host)) }
                continue
            }
            for (w, s) in zip(ws, parseDirtyOutput(res.stdout, count: ws.count, host: host)) { out[w.id] = s }
        }
        return out
    }
}

extension DirtyCheckRoute: Hashable {}

// MARK: Removing

/// The one command a confirmed row runs (the CLI runner adds `--json`). `--force` discards uncommitted files, which
/// is why a row is only offered, and only removed, after the check found none.
public func removeArgs(_ w: BoardWorkspace) -> [String]? {
    guard let sel = w.selector else { return nil }
    return ["worktree", "rm", "--worktree", sel, "--force", "--environment", w.env]
}

/// What happened to one confirmed row.
public enum CloseOutcome: Sendable, Equatable {
    case closed
    /// Not removed: it changed since the confirmation (new uncommitted files, a running agent, gone).
    case skipped(String)
    case failed(String)
}

/// The confirmed rows that may still be removed now, given a fresh snapshot, PR states and uncommitted check:
/// only ids from `confirmed`, and each still a candidate, clean and without a running agent. The rest are skipped,
/// with the reason.
public func recheck(confirmed: [String], _ snap: BoardSnapshot, status: (BoardPr) -> PrStatus?,
                    dirty: [String: DirtyState]) -> (go: [BoardWorkspace], skipped: [String: String]) {
    let rows = Dictionary(closeRows(snap, status: status, dirty: dirty).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var go: [BoardWorkspace] = []
    var skipped: [String: String] = [:]
    for id in confirmed {
        guard let w = snap.workspaces.first(where: { $0.id == id }) else { skipped[id] = L("no longer listed by Orca"); continue }
        if case .dirty(let n) = dirty[id] { skipped[id] = L("%d uncommitted changes now", n); continue }
        guard let r = rows[id] else { skipped[id] = L("no longer eligible"); continue }
        if let b = r.blocker { skipped[id] = b; continue }
        go.append(w)
    }
    return (go, skipped)
}

public func closeSummaryText(closed: Int, skipped: Int, failed: Int) -> String {
    var parts = [L(closed == 1 ? "%d worktree closed" : "%d worktrees closed", closed)]
    if skipped > 0 { parts.append(L("%d skipped", skipped)) }
    if failed > 0 { parts.append(L("%d failed", failed)) }
    return parts.joined(separator: " · ")
}
