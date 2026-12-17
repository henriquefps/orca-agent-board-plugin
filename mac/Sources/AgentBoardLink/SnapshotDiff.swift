import AgentBoardCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// Field-by-field comparison of two board snapshots (the CLI path's and OrcaLink's), with redacted examples:
/// text fields show only their length and a short hash, never their words. Used by the probe's `parity` command
/// and the app's parity guard (`AGENTBOARD_PARITY=1`).
public struct ParityReport: Sendable, Equatable {
    public struct FieldStat: Sendable, Equatable { public var compared = 0, differ = 0; public var examples: [String] = [] }

    public var onlyCli: [String] = [], onlyLink: [String] = []
    public var agentsOnlyCli: [String] = [], agentsOnlyLink: [String] = []
    public var workspaces = 0, agents = 0
    public var fields: [String: FieldStat] = [:]
    public var projectNameDiffs: [String] = []
    /// Every difference as `field|id|cli|link`, for checking whether a difference persists across two reads.
    public var differences: Set<String> = []

    public var clean: Bool {
        onlyCli.isEmpty && onlyLink.isEmpty && agentsOnlyCli.isEmpty && agentsOnlyLink.isEmpty && projectNameDiffs.isEmpty
            && fields.values.allSatisfy { $0.differ == 0 }
    }
    public var differCount: Int { fields.values.reduce(0) { $0 + $1.differ } }

    mutating func note(_ field: String, _ id: String, _ a: String, _ b: String) {
        var s = fields[field] ?? FieldStat()
        s.compared += 1
        if a != b {
            s.differ += 1
            differences.insert("\(field)|\(id)|\(a)|\(b)")
            if s.examples.count < 3 { s.examples.append("\(SnapshotDiff.redactId(id)): cli=\(a) link=\(b)") }
        }
        fields[field] = s
    }

    /// Only the differences also present in `other` (a second read), with the same values on both sides: a chat
    /// that changed between the two paths' reads shows other values, or none, the second time.
    public func persisting(in other: ParityReport) -> ParityReport {
        var r = self
        let keep = differences.intersection(other.differences)
        r.differences = keep
        for (k, v) in r.fields where v.differ > 0 {
            let n = keep.filter { $0.hasPrefix(k + "|") }.count
            r.fields[k]?.differ = n
            if n == 0 { r.fields[k]?.examples = [] }
        }
        r.onlyCli = onlyCli.filter(other.onlyCli.contains)
        r.onlyLink = onlyLink.filter(other.onlyLink.contains)
        r.agentsOnlyCli = agentsOnlyCli.filter(other.agentsOnlyCli.contains)
        r.agentsOnlyLink = agentsOnlyLink.filter(other.agentsOnlyLink.contains)
        r.projectNameDiffs = projectNameDiffs.filter(other.projectNameDiffs.contains)
        return r
    }

    /// One line per finding, redacted.
    public var lines: [String] {
        var out = ["workspaces \(workspaces), agents \(agents), differences \(differCount)"]
        if !onlyCli.isEmpty { out.append("workspaces only in CLI: \(onlyCli.count) \(onlyCli.prefix(5).map(SnapshotDiff.redactId))") }
        if !onlyLink.isEmpty { out.append("workspaces only in OrcaLink: \(onlyLink.count) \(onlyLink.prefix(5).map(SnapshotDiff.redactId))") }
        if !agentsOnlyCli.isEmpty { out.append("agents only in CLI: \(agentsOnlyCli.count) \(agentsOnlyCli.prefix(5).map(SnapshotDiff.redactId))") }
        if !agentsOnlyLink.isEmpty { out.append("agents only in OrcaLink: \(agentsOnlyLink.count) \(agentsOnlyLink.prefix(5).map(SnapshotDiff.redactId))") }
        if !projectNameDiffs.isEmpty { out.append("project names differing: \(projectNameDiffs.count)") }
        for (k, s) in fields.sorted(by: { $0.key < $1.key }) where s.differ > 0 {
            out.append("  \(k): \(s.differ) of \(s.compared) differ")
            for e in s.examples { out.append("      \(e)") }
        }
        return out
    }
}

public enum SnapshotDiff {
    /// A text field as it may appear in a log: its length and the first 6 hex of its SHA-256.
    public static func redact(_ s: String?) -> String {
        guard let s else { return "nil" }
        let h = SHA256.hash(data: Data(s.utf8)).prefix(3).map { String(format: "%02x", $0) }.joined()
        return "text(\(s.count), #\(h))"
    }

    /// Ids keep their host label and the first 8 characters of each part (no workspace names or paths).
    public static func redactId(_ id: String) -> String {
        id.split(separator: "|", omittingEmptySubsequences: false).enumerated()
            .map { $0.offset == 0 ? String($0.element) : String($0.element.prefix(12)) }.joined(separator: "|")
    }

    public static func compare(cli a: BoardSnapshot, link b: BoardSnapshot) -> ParityReport {
        var r = ParityReport()
        let wa = Dictionary(a.workspaces.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        let wb = Dictionary(b.workspaces.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        r.onlyCli = wa.keys.filter { wb[$0] == nil }.sorted()
        r.onlyLink = wb.keys.filter { wa[$0] == nil }.sorted()
        for (k, v) in a.projects where b.projects[k] != nil && b.projects[k] != v { r.projectNameDiffs.append(k) }
        let t = redact
        for id in wa.keys.sorted() {
            guard let x = wa[id], let y = wb[id] else { continue }
            r.workspaces += 1
            r.note("ws.env", id, x.env, y.env)
            r.note("ws.selector", id, t(x.selector), t(y.selector))
            r.note("ws.environmentId", id, x.environmentId ?? "nil", y.environmentId ?? "nil")
            r.note("ws.project", id, t(x.project), t(y.project))
            r.note("ws.repo", id, t(x.repo), t(y.repo))
            r.note("ws.name", id, t(x.name), t(y.name))
            r.note("ws.branch", id, t(x.branch), t(y.branch))
            r.note("ws.path", id, t(x.path), t(y.path))
            r.note("ws.kanban", id, x.kanban ?? "nil", y.kanban ?? "nil")
            r.note("ws.unread", id, "\(x.unread)", "\(y.unread)")
            r.note("ws.pinned", id, "\(x.pinned)", "\(y.pinned)")
            r.note("ws.isMain", id, "\(x.isMain)", "\(y.isMain)")
            r.note("ws.floating", id, "\(x.floating)", "\(y.floating)")
            r.note("ws.prs", id, t(x.prs.map(\.url).joined(separator: ",")), t(y.prs.map(\.url).joined(separator: ",")))
            r.note("ws.parentId", id, t(x.parentId), t(y.parentId))
            r.note("ws.parentMissing", id, "\(x.parentMissing)", "\(y.parentMissing)")
            r.note("ws.bot", id, t(x.bot), t(y.bot))
            r.note("ws.workBot", id, t(x.workBot), t(y.workBot))
            r.note("ws.lastAt", id, "\(x.lastAt)", "\(y.lastAt)")
            r.note("ws.agentCount", id, "\(x.agents.count)", "\(y.agents.count)")
            let aa = Dictionary(x.agents.map { ($0.id, $0) }, uniquingKeysWith: { p, _ in p })
            let ab = Dictionary(y.agents.map { ($0.id, $0) }, uniquingKeysWith: { p, _ in p })
            r.agentsOnlyCli += aa.keys.filter { ab[$0] == nil }.sorted()
            r.agentsOnlyLink += ab.keys.filter { aa[$0] == nil }.sorted()
            for aid in aa.keys.sorted() {
                guard let p = aa[aid], let q = ab[aid] else { continue }
                r.agents += 1
                r.note("agent.kind", aid, p.kind.rawValue, q.kind.rawValue)
                r.note("agent.agent", aid, p.agent ?? "nil", q.agent ?? "nil")
                r.note("agent.state", aid, p.state.rawValue, q.state.rawValue)
                r.note("agent.outcome", aid, p.outcome ?? "nil", q.outcome ?? "nil")
                r.note("agent.interrupted", aid, "\(p.interrupted)", "\(q.interrupted)")
                r.note("agent.title", aid, t(p.title), t(q.title))
                r.note("agent.prompt", aid, t(p.prompt), t(q.prompt))
                r.note("agent.last", aid, t(p.last), t(q.last))
                r.note("agent.background", aid, p.background.joined(separator: ","), q.background.joined(separator: ","))
                r.note("agent.updatedAt", aid, "\(p.updatedAt)", "\(q.updatedAt)")
                r.note("agent.unread", aid, "\(p.unread)", "\(q.unread)")
                r.note("agent.terminal", aid, t(p.terminal), t(q.terminal))
                r.note("agent.paneKey", aid, t(p.paneKey), t(q.paneKey))
                r.note("agent.orcaSessionId", aid, p.orcaSessionId ?? "nil", q.orcaSessionId ?? "nil")
            }
        }
        return r
    }
}
