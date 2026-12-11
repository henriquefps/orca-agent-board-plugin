import AgentBoardCore
import Foundation
import OrcaLink

/// One host as the connection layer sees it: which board host it is, how the CLI would annotate its rows, which
/// Orca runtime should answer, and the Keychain account of its credential.
public struct LinkTarget: Equatable, Sendable {
    /// `local` for this Mac, else the paired environment's id (stable when the environment is renamed).
    public var key: String
    public var host: CliHost
    public var environment: WorkspaceAddress.Environment
    /// The runtime `orca environment list` says this environment is; a host answering with another one is
    /// refused. Nil for this Mac.
    public var runtimeId: String?
    /// Where a pairing link for this host should point: 127.0.0.1 for this Mac, the endpoint's host otherwise.
    public var address: String?

    public init(key: String, host: CliHost, environment: WorkspaceAddress.Environment, runtimeId: String? = nil, address: String? = nil) {
        self.key = key; self.host = host; self.environment = environment; self.runtimeId = runtimeId; self.address = address
    }

    public var isLocal: Bool { key == LinkTarget.localKey }
    /// The Keychain account of this host's credential (service `dev.hfps.agent-board.link`).
    public var account: String { LinkTarget.accountPrefix + key }

    public static let localKey = "local"
    public static let accountPrefix = "board:"

    /// This Mac plus every paired environment, from `orca environment list` (the same list the CLI path reads).
    public static func targets(_ envList: JSON) -> [LinkTarget] {
        var out = [LinkTarget(key: localKey, host: CliHost(env: "local", label: LOCAL_HOST), environment: .local, address: "127.0.0.1")]
        let hosts = hostsFromEnvironments(envList)
        for e in envList["environments"].array {
            guard let id = e["id"].optString, let h = hosts.first(where: { $0.id == id }) else { continue }
            out.append(LinkTarget(key: id, host: h, environment: .init(id: id, name: e["name"].optString),
                                  runtimeId: e["runtimeId"].optString, address: sshHostOf(environment: e)))
        }
        return out
    }
}

public enum LinkReadError: Error, CustomStringConvertible, Equatable {
    case notConnected
    /// A remote row names a parent in this Mac's store, and this Mac's installation id is unknown (its own link
    /// is not up): only the CLI can annotate it.
    case needsLocalInstallation
    public var description: String {
        switch self {
        case .notConnected: return "OrcaLink is not connected."
        case .needsLocalInstallation: return "This Mac's installation id is unknown (its OrcaLink is not connected)."
        }
    }
}

/// The board's reads over OrcaLink, shaped exactly like the CLI's answers so the board's own mapping
/// (`snapshotFromCli`, `floatingWorkspace`) builds the same snapshot.
public enum LinkRead {
    /// `worktree.ps` + `repo.list`, annotated as `orca worktree ps --json` annotates its rows.
    public static func hostData(_ c: OrcaLinkConnection, target: LinkTarget, localInstallationId: String?,
                                timeout: TimeInterval = 30) async throws -> CliHostData {
        async let ps = c.worktreePs(timeout: timeout)
        async let repos = c.repoList(timeout: timeout)
        let psJ = try await ps, reposJ = try await repos
        let rows = (psJ["worktrees"].raw as? [[String: Any]]) ?? []
        if localInstallationId == nil, !target.isLocal, rows.contains(where: { $0["crossStoreParent"] != nil && !($0["crossStoreParent"] is NSNull) }) {
            throw LinkReadError.needsLocalInstallation
        }
        var obj = psJ.object
        obj["worktrees"] = WorkspaceAddress.annotate(rows: rows, environment: target.environment, localInstallationId: localInstallationId)
        return CliHostData(host: target.host, ps: JSON(obj), repos: reposFromCli(host: target.host.label, JSON(reposJ.raw)))
    }

    /// This machine's installation id (`worktree.lineageList`), for parents that live in another store.
    public static func installationId(_ c: OrcaLinkConnection) async -> String? {
        try? await c.call(LinkMethod.lineageList, timeout: 10)["installationId"].optString
    }

    /// The floating workspace's chats: `agent.show` for each id, as the CLI path's `orca agent show` does.
    public static func floating(_ c: OrcaLinkConnection, ids: [String]) async -> BoardWorkspace? {
        let ids = Array(ids.prefix(FloatingStore.limit))
        if ids.isEmpty { return nil }
        let shows: [(Int, JSON)] = await withTaskGroup(of: (Int, JSON?).self) { g in
            for (i, id) in ids.enumerated() {
                g.addTask { (i, (try? await c.call(LinkMethod.agentShow, params: ["id": id], timeout: 10)).map { JSON($0.raw) }) }
            }
            var out: [(Int, JSON)] = []
            for await (i, j) in g { if let j { out.append((i, j)) } }
            return out
        }
        return floatingWorkspace(shows.sorted { $0.0 < $1.0 }.map(\.1))
    }
}
