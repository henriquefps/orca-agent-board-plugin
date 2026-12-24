import AgentBoardCore
import Foundation
import OrcaLink

// `@` in the phone's chat (docs/phone.md, "Mentions"): the owner's agent sessions, from the board's own snapshot (every
// machine it reads, the same `worktree.ps` rows `orca worktree ps` prints, so no call of its own); the chat's host's
// bots with what each is for, and one level down a bot's chats; and the chat's workspace's files and folders.

/// An agent session `@` offers; `ref` is its `orca_session_id:<id>`.
struct MentionAgentVM: Encodable { var ref: String; var name: String; var agent: String?; var place: String; var machine: String; var at: Int64 }
struct MentionBotVM: Encodable { var id: String; var name: String; var purpose: String?; var avatar: AvatarVM }

extension ChatPort {
    // The fakes in tests offer none; OrcaLinkConnection and DemoChat answer.
    public func chatMentionBots() async throws -> [ChatMentionBot] { [] }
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
        let port = target.port, host = target.header.machine
        let bots = port.supports(ChatCapability.bots) ? (try? await port.chatMentionBots()) ?? [] : []
        let botVMs = bots.map { b -> MentionBotVM in
            // The board's picture of the bot when it has its home, else its mascot, emoji or initial.
            var w = snap.workspaces.first { $0.host == host && $0.botId == b.id } ?? BoardWorkspace(id: "", bot: b.name)
            if w.botId == nil { w.avatar = BotInfo(id: b.id, name: b.name, avatar: b.avatar, avatarColor: b.avatarColor).boardAvatar(host: host) }
            return MentionBotVM(id: b.id, name: b.name, purpose: b.purpose, avatar: ViewModels.avatar(w, inputs))
        }
        return .object(["agents": wire(Array(agents.prefix(Self.maxMentionAgents))), "bots": wire(botVMs),
                        "chats": .bool(port.supports(ChatCapability.botChatMentions))])
    }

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
