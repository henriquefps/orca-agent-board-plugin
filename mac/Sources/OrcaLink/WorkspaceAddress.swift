import Foundation

/// The fields `orca worktree ps --json` adds to the host's `worktree.ps` rows (`environment`, `address`,
/// `parent`, `addressUnavailable`): a port of the CLI's own annotation, so rows read over OrcaLink look like the
/// CLI's. Pure: the caller says which Orca environment the host is (matched by runtime id) and, for chats whose
/// parent lives in another store, this machine's installation id.
public enum WorkspaceAddress {
    public struct Environment: Equatable, Sendable {
        public var id: String?
        public var name: String?
        public init(id: String?, name: String?) { self.id = id; self.name = name }
        public static let local = Environment(id: "local", name: "local")
        var json: [String: Any] { ["id": id ?? NSNull(), "name": name ?? NSNull()] }
    }

    struct Row {
        var id: String
        var hostId: String?
        var identityKey: String?
        var parentWorktreeId: String?
        var parentFolderKey: String?
        var crossStoreParent: [String: Any]?

        init(_ r: [String: Any]) {
            id = r["worktreeId"] as? String ?? ""
            hostId = r["hostId"] as? String
            identityKey = (r["identity"] as? [String: Any])?["key"] as? String
            parentWorktreeId = r["parentWorktreeId"] as? String
            parentFolderKey = (r["workspaceLineage"] as? [String: Any])?["parentWorkspaceKey"] as? String
            crossStoreParent = (r["crossStoreParent"] as? [String: Any])?["parent"] as? [String: Any]
        }
    }

    /// Rows with the CLI's annotation fields merged in.
    public static func annotate(rows: [[String: Any]], environment: Environment, localInstallationId: String?) -> [[String: Any]] {
        let parsed = rows.map(Row.init)
        var byId: [String: [Row]] = [:]
        for r in parsed { byId[r.id, default: []].append(r) }
        return zip(rows, parsed).map { raw, row in
            var out = raw
            let parent = parentOf(row, byId: byId, environment: environment, localInstallationId: localInstallationId)
            out["environment"] = environment.json
            out["parent"] = parent ?? NSNull()
            guard let route = environment.id else {
                out["address"] = NSNull()
                out["addressUnavailable"] = "one-off-connection"
                return out
            }
            switch selector(row, byId: byId) {
            case .selector(let s): out["address"] = address(route, s)
            case .unavailable(let why): out["address"] = NSNull(); out["addressUnavailable"] = why
            }
            return out
        }
    }

    enum Selected { case selector(String), unavailable(String) }

    static func address(_ environment: String, _ worktree: String) -> [String: Any] {
        ["environment": environment, "worktree": worktree, "line": "--environment \(shellQuote(environment)) --worktree \(shellQuote(worktree))"]
    }

    static func selector(_ row: Row, byId: [String: [Row]]) -> Selected {
        let sharing = byId[row.id]?.count ?? 1
        if row.hostId?.trimmingCharacters(in: .whitespaces) == "runtime:unresolved-owner" { return .unavailable("unverifiable-row") }
        if folderId(row.id) != nil { return sharing > 1 ? .unavailable("duplicate-folder-id") : .selector(row.id) }
        if let k = row.identityKey, !k.isEmpty { return .selector("identity:\(k)") }
        guard let h = row.hostId, isExecutionHostId(h), sharing <= 1 else { return .unavailable("unverifiable-row") }
        return .selector("id:\(row.id)")
    }

    static func parentOf(_ row: Row, byId: [String: [Row]], environment: Environment, localInstallationId: String?) -> [String: Any]? {
        func same(_ selector: String, _ parentRow: Row?) -> [String: Any] {
            var addr: Any = NSNull()
            if let route = environment.id {
                let resolved: Selected = parentRow.map { Self.selector($0, byId: byId) } ?? .selector(selector)
                if case .selector(let s) = resolved { addr = address(route, s) }
            }
            return ["state": "known", "selector": selector, "environment": environment.json, "address": addr]
        }
        if let p = row.parentWorktreeId, !p.isEmpty {
            let parentRow = byId[p]?.first { ($0.hostId ?? "") == (row.hostId ?? "") }
            return same("id:\(p)", parentRow)
        }
        if let key = row.parentFolderKey, !key.isEmpty {
            return same(key, byId[key]?.first)
        }
        guard let ref = row.crossStoreParent, let key = ref["workspaceKey"] as? String else { return nil }
        let sel: String = {
            if key.hasPrefix("worktree:"), key.count > 9 { return "id:\(key.dropFirst(9))" }
            return key
        }()
        if let local = localInstallationId, ref["installationId"] as? String == local {
            return ["state": "known", "selector": sel, "environment": Environment.local.json, "address": address("local", sel)]
        }
        return ["state": "unknown-environment", "selector": sel, "environment": NSNull(), "address": NSNull()]
    }

    static func folderId(_ id: String) -> String? {
        guard id.hasPrefix("folder:"), id.count > 7 else { return nil }
        return String(id.dropFirst(7))
    }

    static func isExecutionHostId(_ v: String) -> Bool {
        let s = v.trimmingCharacters(in: .whitespacesAndNewlines)
        if s == "local" { return true }
        for prefix in ["ssh:", "runtime:"] where s.hasPrefix(prefix) {
            let rest = s.dropFirst(prefix.count)
            return !rest.isEmpty && !rest.contains("|") && (rest.removingPercentEncoding.map { !$0.isEmpty } ?? false)
        }
        return false
    }

    /// The CLI's shell quoting for an address line: bare when safe, else single-quoted.
    static func shellQuote(_ s: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
        if !s.isEmpty, s.unicodeScalars.allSatisfy({ safe.contains($0) }) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
