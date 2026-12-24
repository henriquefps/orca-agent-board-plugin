import AgentBoardCore
import Foundation
import OrcaLink

// `@` in the phone's chat (docs/phone.md, "Mentions"): the owner's agent sessions, from the board's own snapshot (every
// machine it reads, the same `worktree.ps` rows `orca worktree ps` prints, so no call of its own); the chat's host's
// bots with what each is for, and one level down a bot's chats; the bots of the machines paired with that host; and the
// chat's workspace's files and folders.

/// An agent session `@` offers; `ref` is its `orca_session_id:<id>`.
struct MentionAgentVM: Encodable { var ref: String; var name: String; var agent: String?; var place: String; var machine: String; var at: Int64 }
/// A bot `@` offers. On another machine than the chat's: `machine` is that machine's name, and `address` what its mention
/// names in place of `bot:<id>`.
struct MentionBotVM: Encodable { var id: String; var name: String; var purpose: String?; var avatar: AvatarVM; var machine: String?; var address: String? }

extension ChatPort {
    // The fakes in tests offer none; OrcaLinkConnection and DemoChat answer.
    public func chatMentionBots(timeout: TimeInterval) async throws -> [ChatMentionBot] { [] }
    public var chatPeer: ChatPeer { ChatPeer() }
    public func chatPairedServers(timeout: TimeInterval) async throws -> [ChatPairedServer] { [] }
    public func chatMentionBotChats(botId: String, callerSessionId: String) async throws -> [ChatMentionChat] { [] }
    public func chatMentionFiles(worktree: String, query: String, limit: Int) async throws -> [String] { [] }
}

extension ChatHub {
    /// At most this many sessions, the newest: the phone filters them as the person types.
    static let maxMentionAgents = 300

    /// `chat.mentions {key}`: `{agents, bots, chats}`; `chats` says whether a bot's chats can be picked.
    func mentions(_ target: ChatTarget) async -> WireValue {
        let inputs = engine.inputs, snap = inputs.snapshot
        var agents: [MentionAgentVM] = []
        for w in snap.workspaces where w.staleSince == nil {
            let place = w.bot ?? (w.isMain || w.name.isEmpty ? w.repo : "\(w.repo)/\(w.name)")
            for a in w.agents {
                guard let ref = orcaSessionRef(a), ref != target.header.sessionRef,
                      let title = a.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { continue }
                agents.append(MentionAgentVM(ref: ref, name: title, agent: a.agent, place: place, machine: w.host, at: a.updatedAt))
            }
        }
        agents.sort { $0.at > $1.at }
        let port = target.port
        let bots = port.supports(ChatCapability.bots) ? (try? await port.chatMentionBots(timeout: 15)) ?? [] : []
        return .object(["agents": wire(Array(agents.prefix(Self.maxMentionAgents))), "bots": wire(bots.map { mentionBot($0, host: target.header.machine) }),
                        "chats": .bool(port.supports(ChatCapability.botChatMentions))])
    }

    private func mentionBot(_ b: ChatMentionBot, host: String) -> MentionBotVM {
        // The board's picture of the bot when it has its home, else its mascot, emoji or initial.
        var w = engine.inputs.snapshot.workspaces.first { $0.host == host && $0.botId == b.id } ?? BoardWorkspace(id: "", bot: b.name)
        if w.botId == nil { w.avatar = BotInfo(id: b.id, name: b.name, avatar: b.avatar, avatarColor: b.avatarColor).boardAvatar(host: host) }
        return MentionBotVM(id: b.id, name: b.name, purpose: b.purpose, avatar: ViewModels.avatar(w, engine.inputs))
    }

    /// How long another machine has to answer before its bots are left out.
    static let peerTimeout: TimeInterval = 3

    /// `chat.mentionPeers {key}`: `{bots}`, those of the other machines the chat's host can ask, as Orca mobile offers
    /// them: a server the host is paired to (`bot:<id>@<server>`), else a machine paired to the host
    /// (`bot:<id>@client:<installation id>`). Asked apart from `chat.mentions`, so the list never waits on them.
    func mentionPeers(_ target: ChatTarget) async -> WireValue {
        let port = target.port, own = target.header.machine, me = port.chatPeer, limit = Self.peerTimeout
        guard port.supports(ChatCapability.bots) else { return .object(["bots": .array([])]) }
        let peers = await engine.chatPorts().filter { $0.host != own && $0.port !== port && $0.port.supports(ChatCapability.bots) }
        async let paired = try? port.chatPairedServers(timeout: limit)
        let reads = peers.map { peer in
            Task { () -> ([ChatMentionBot], [ChatPairedServer]) in
                async let bots = try? peer.port.chatMentionBots(timeout: limit)
                async let servers = try? peer.port.chatPairedServers(timeout: limit)
                return (await bots ?? [], await servers ?? [])
            }
        }
        let servers = await paired ?? []
        var out: [MentionBotVM] = []
        for (peer, read) in zip(peers, reads) {
            let (bots, itsServers) = await read.value, it = peer.port.chatPeer
            let server = servers.first { $0.key == it.serverKey }, at: String
            if let server, let id = server.environmentId.addingPercentEncoding(withAllowedCharacters: Self.unreserved) {
                at = id
            } else if itsServers.contains(where: { $0.key == me.serverKey && $0.asks }), let id = it.installationId,
                      id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil {
                at = "client:\(id)"
            } else { continue }
            // The board calls the engine's own machine "Local", which says nothing in another machine's chat.
            let machine = peer.host == LOCAL_HOST ? server?.name ?? it.machineName ?? peer.host : peer.host
            out += bots.map { b in
                var vm = mentionBot(b, host: peer.host)
                vm.machine = machine; vm.address = "bot:\(b.id)@\(at)"
                return vm
            }
        }
        return .object(["bots": wire(out)])
    }

    /// What Orca leaves as it is in a mention's server id.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")

    /// The items with their bot senders' mascots: as the sender's home on the board has it now, else the one the message
    /// was sent with, on the plain tile (a bot the board does not see).
    func withMascots(_ items: [ChatItem]) -> [ChatItem] {
        guard items.contains(where: { $0.from?.senders.contains { $0.bot == true } == true }) else { return items }
        let snap = engine.inputs.snapshot
        return items.map { item in
            var item = item
            for (n, s) in (item.from?.senders ?? []).enumerated() where s.bot == true {
                let w = findAgent(orcaSession: s.address, in: snap)?.1
                let name = w?.bot ?? w?.workBot ?? s.name
                let home = name.flatMap { b in snap.workspaces.first { $0.bot == b && (w == nil || $0.host == w?.host) } }
                var face = home?.avatar ?? .initial
                if face == .initial { face = BotInfo(id: "", name: "", avatar: s.avatar).boardAvatar(host: "") }
                guard case .mascot(let id, let color, _) = face else { continue }
                item.from?.senders[n].mascot = id
                item.from?.senders[n].tile = color
                item.from?.senders[n].rim = isDarkTile(color) ? true : nil
            }
            return item
        }
    }

    func withMascots(_ page: ChatPage) -> ChatPage {
        var page = page
        page.items = withMascots(page.items)
        return page
    }

    /// `chat.mentionChats {key, botId}`: the bot's chats a pick can name.
    func mentionChats(_ target: ChatTarget, botId: String) async throws -> WireValue {
        guard target.port.supports(ChatCapability.botChatMentions) else {
            throw IntentError("unsupported", L("This computer's Orca doesn't take a bot's chats from paired devices."))
        }
        return .object(["chats": wire(try await target.port.chatMentionBotChats(botId: botId, callerSessionId: target.sessionId))])
    }

    /// `chat.mentionFiles {key, query}`: the workspace's paths for the query; none from a host without the search.
    func mentionFiles(_ target: ChatTarget, query: String) async throws -> WireValue {
        do {
            return .object(["paths": wire(try await target.port.chatMentionFiles(worktree: target.worktree, query: query, limit: 16))])
        } catch let e as RPCError where e.code == "method_not_found" {
            return .object(["paths": .array([])])
        }
    }
}
