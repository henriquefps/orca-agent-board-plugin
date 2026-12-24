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

    /// The host's bots (`bots.list`): Home Chat session and picture reference, and the groups its Orca files bots in. Nil when the host does not answer
    /// it (an older host, or a refusal): the board then reads bot homes the CLI's way.
    public static func bots(_ c: OrcaLinkConnection, timeout: TimeInterval = 5) async -> (bots: [BotInfo], groups: [BotGroup])? {
        guard let j = try? await c.call(LinkMethod.botsList, timeout: timeout) else { return nil }
        if let sink = HostLink.debugSink {
            let first = j["bots"].array.first?.object.keys.sorted() ?? []
            sink("bots.list: \(j["bots"].array.count) bots, fields \(first)")
        }
        if let r = botsRecordSink { r(BotsFrame.redacted(j.raw)) }
        return (botsFromList(JSON(j.raw)), botGroupsFromList(JSON(j.raw)))
    }

    /// Optional sink for `bots.list` answers, redacted (`BotsFrame.redacted`), for recording fixtures. Debug only.
    public nonisolated(unsafe) static var botsRecordSink: (@Sendable (Any) -> Void)?

    /// A bot's uploaded picture (`bots.avatar.read {botId}` → `{png: <base64> | null}`), decoded; never logged.
    public static func avatar(_ c: OrcaLinkConnection, botId: String, timeout: TimeInterval = 15) async -> Data? {
        guard let j = try? await c.call(LinkMethod.botsAvatar, params: ["botId": botId], timeout: timeout),
              let b64 = j["png"].optString else { return nil }
        return Data(base64Encoded: b64, options: .ignoreUnknownCharacters)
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

/// `bots.list` answers with every name, text and id replaced, for test fixtures: the keys, types and nesting stay;
/// ids become `id-1`, `id-2`, … (the same id the same placeholder, so a bot's home chat and folder still match);
/// `avatar` keeps its kind (`mascot:<Orca's mascot id>`, `upload:v<n>`, an emoji) and nothing else; other
/// strings become `<n chars>`. Pictures are never part of it.
public enum BotsFrame {
    static let idKeys: Set<String> = ["id", "botId", "folderWorkspaceId", "chatSessionId", "sessionId", "worktreeId", "accountId", "teamId", "userId", "channelId"]

    /// A dictionary key or value that is an id rather than a field name: a UUID-like run of hex and dashes, or
    /// anything with `:` or `/` (`folder:…`, paths).
    static func looksLikeId(_ s: String) -> Bool {
        if s.contains(":") || s.contains("/") { return true }
        return s.count >= 16 && s.allSatisfy { $0.isHexDigit || $0 == "-" }
    }

    public static func redacted(_ raw: Any?) -> Any {
        var ids: [String: String] = [:]
        func placeholder(_ s: String) -> String {
            if let hit = ids[s] { return hit }
            let p = "id-\(ids.count + 1)"; ids[s] = p; return p
        }
        func walk(_ v: Any?, key: String, depth: Int) -> Any {
            switch v {
            case let d as [String: Any]:
                if depth > 6 { return "<object>" }
                var out: [String: Any] = [:]
                for (k, x) in d { out[looksLikeId(k) ? placeholder(k) : k] = walk(x, key: k, depth: depth + 1) }
                return out
            case let a as [Any]:
                return a.prefix(20).map { walk($0, key: key, depth: depth + 1) }
            case let s as String:
                if key == "avatar" {
                    if s.hasPrefix("mascot:") { return s }
                    if s.hasPrefix("upload:") { return "upload:v\(s.count)" }
                    return s.count <= 4 ? "🙂" : "<\(s.count) chars>"
                }
                if idKeys.contains(key) || key.hasSuffix("Id") || looksLikeId(s) { return placeholder(s) }
                return "<\(s.count) chars>"
            case nil, is NSNull: return NSNull()
            default: return v!
            }
        }
        return walk(raw, key: "", depth: 0)
    }
}
