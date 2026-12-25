import Foundation

/// Capability strings. Hosts advertise theirs in `status.get`; clients declare theirs at auth. OrcaLink never
/// checks Orca versions: a feature is used when its capability is advertised, and skipped otherwise.
public enum HostCapability {
    /// `agentSession.subscribe` accepts `capabilities.promptSuggestions` (its params are strict: older hosts
    /// refuse the whole subscribe if it is sent).
    public static let promptSuggestions = "agent-session.prompt-suggestions.v1"
    /// `pairing.exchangeTicket`: swap the access link's token for one only this client holds.
    public static let ticketExchange = "pairing.ticket-exchange.v1"
    /// The host accepts an E2EE v2 hello offering AES-256-GCM frames.
    public static let aes256Gcm = "pairing.e2ee-v2-aes256gcm.v1"
    /// The host takes `clientCapabilities` on v2 token auth (older v2 hosts answer `bad_auth`).
    public static let tokenCapabilities = "pairing.e2ee-v2-token-capabilities.v1"
}

public enum ClientCapabilities {
    /// What a read-only board declares. Each one only changes what the host sends back:
    /// structured chats readable (plain and Claude), turn items, bot items' waiting state, large replies in
    /// parts, and gzip-compressed frames.
    public static let reader: [String] = [
        "agent-session.structured.v1",
        "agent-session.structured.claude.v1",
        "agent-session.turn-item.v1",
        "bots.item-waiting.v1",
        "items.wait-ended.v1",
        "rpc.staged-reply.v1",
        "transport.compressed-frames.v1",
    ]
    /// What the engine declares, which also serves the phone's chat: a chat's stream then carries its workflows' phases
    /// and agents (`children`) and its finished work (`finishedRuns`). Nothing else the host sends changes.
    public static let chat = reader + ["agent-session.background-task-child-views.v1", "agent-session.background-task-finished-runs.v1"]
}

/// The board's RPC methods, all read-only except the one-time pairing exchange and (0.10.0) renaming a chat, which the
/// board sends through `HostLink.call` (see `ChatRename`). The phone's chat view has its own, writes included
/// (`ChatMethod`, AgentSession.swift).
public enum LinkMethod {
    public static let status = "status.get"
    public static let exchangeTicket = "pairing.exchangeTicket"
    public static let worktreePs = "worktree.ps"
    public static let repoList = "repo.list"
    public static let lineageList = "worktree.lineageList"
    public static let subscribeStatus = "agentSession.subscribeStatus"
    /// The host's sidebar events (worktrees, repos, terminal agent rows, metadata, PR links), as Orca's desktop and
    /// phone clients use them. No capability is advertised for it; a host without it answers `method_not_found`.
    public static let clientEvents = "runtime.clientEvents.subscribe"
    public static let subscribe = "agentSession.subscribe"
    public static let unsubscribe = "agentSession.unsubscribe"
    /// One chat's card data (what `orca agent show` prints); the board reads floating-workspace chats with it.
    public static let agentShow = "agent.show"
    /// 0.10.0: the host's bots (`{bots: [{id, name, folderWorkspaceId, avatar, chatSessionId, …}], botsEnabled}`).
    public static let botsList = "bots.list"
    /// 0.10.0: one bot's uploaded picture, `{botId}` → `{png: <base64> | null}`.
    public static let botsAvatar = "bots.avatar.read"
}

extension OrcaLinkConnection {
    public func supports(_ capability: String) -> Bool { hostStatus?.supports(capability) ?? false }

    /// `worktree.ps`: every workspace with its agents (the CLI's `orca worktree ps` before it annotates rows).
    public func worktreePs(limit: Int = 10000, timeout: TimeInterval = 30) async throws -> LinkJSON {
        try await call(LinkMethod.worktreePs, params: ["limit": limit], timeout: timeout)
    }

    public func repoList(timeout: TimeInterval = 30) async throws -> LinkJSON {
        try await call(LinkMethod.repoList, timeout: timeout)
    }

    /// One stream for every chat on the host: a `snapshot`, then `status` events.
    public func subscribeStatus() -> LinkSubscription {
        subscribe(LinkMethod.subscribeStatus, params: [String: Any]())
    }

    /// The host's client events: a `ready` frame, then one `{type, …}` per change (see `ClientEvent`).
    public func subscribeClientEvents() -> LinkSubscription {
        subscribe(LinkMethod.clientEvents, params: [String: Any]())
    }

    /// One chat's stream. `promptSuggestions` is sent only when the host advertises it; it makes this client a
    /// reader the host generates suggestions for (a small model call per turn that ends while subscribed).
    public func subscribeSession(_ sessionId: String, promptSuggestions: Bool) -> (LinkSubscription, suggestionsDeclared: Bool) {
        var params: [String: Any] = ["sessionId": sessionId]
        let declare = promptSuggestions && supports(HostCapability.promptSuggestions)
        if declare { params["capabilities"] = ["promptSuggestions": 1] }
        return (subscribe(LinkMethod.subscribe, params: params), declare)
    }
}
