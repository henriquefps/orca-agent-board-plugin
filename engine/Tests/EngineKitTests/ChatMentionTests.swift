import AgentBoardCore
import Foundation
import NIOEmbedded
import OrcaLink
import Testing
@testable import EngineKit

/// `@` in a chat: the board's sessions on every machine (not the chat itself, newest first), the host's bots with what
/// each is for, a bot's chats, and the workspace's paths.
extension ChatTests {
    @Test func mentionsListSessionsBotsChatsAndFiles() async throws {
        let (_, s) = await served()
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        let first = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }
        let cards = first.first { $0["board"] != nil }?["board"]?["items"]?.array ?? []
        let key = try #require(cards.first { $0["chat"] == .bool(true) }?["id"]?.string)
        s.receive(id, #"{"id":"1","type":"chat.open","key":"\#(key)"}"#)
        let opened = try await lines(ch) { ls in self.reply(ls, "1") != nil }
        let own = try #require(reply(opened, "1")?["result"]?["sessionRef"]?.string)

        s.receive(id, #"{"id":"m","type":"chat.mentions","key":"\#(key)"}"#)
        let m = try #require(reply(try await lines(ch) { ls in self.reply(ls, "m") != nil }, "m")?["result"])
        let agents = m["agents"]?.array ?? []
        #expect(agents.count > 5 && !agents.contains { $0["ref"]?.string == own })
        #expect(agents.allSatisfy { $0["ref"]?.string?.hasPrefix("orca_session_id:") == true && $0["name"]?.string?.isEmpty == false })
        #expect(Set(agents.compactMap { $0["machine"]?.string }).count > 1) // every machine the board reads
        let at = agents.compactMap { $0["at"]?.int }
        #expect(at == at.sorted(by: >))
        let bots = m["bots"]?.array ?? []
        #expect(bots.map { $0["name"]?.string } == ["Researcher"] && bots[0]["purpose"]?.string?.isEmpty == false)
        #expect(bots[0]["avatar"]?["mascot"]?.string == "K2" && bots[0]["address"] == nil && m["chats"] == .bool(true))

        s.receive(id, #"{"id":"c","type":"chat.mentionChats","key":"\#(key)","botId":"bot-researcher"}"#)
        let chats = reply(try await lines(ch) { ls in self.reply(ls, "c") != nil }, "c")?["result"]?["chats"]?.array ?? []
        #expect(chats.first?["home"] == .bool(true) && chats.count == 3)

        s.receive(id, #"{"id":"f","type":"chat.mentionFiles","key":"\#(key)","query":"totals"}"#)
        let paths = reply(try await lines(ch) { ls in self.reply(ls, "f") != nil }, "f")?["result"]?["paths"]?.strings
        #expect(paths == ["src/checkout/totals.ts"])
        s.closed(id)
    }

    /// A host with one working bot and a paused one, its key and installation named after it, paired to `servers`.
    private func bots(_ name: String, avatar: String, servers: String = "") -> FakePromptHost {
        let h = FakePromptHost(FakePromptHost.page([]))
        h.chatPeer = ChatPeer(serverKey: "key-\(name)", installationId: "inst-\(name)", machineName: "\(name)-machine")
        h.answers = [
            "bots.list": #"{"botsEnabled":true,"bots":[{"id":"b-\#(name)","name":"Bot of \#(name)","avatar":"\#(avatar)","paused":false},{"id":"p-\#(name)","name":"Paused","avatar":null,"paused":true}]}"#,
            "bots.roster": #"{"bots":[{"id":"b-\#(name)","name":"Bot of \#(name)","agent":"claude","paused":false,"specialty":"Minds \#(name)","linked":[]}]}"#,
            "pairedServerAsks.servers": #"{"servers":[\#(servers)]}"#]
        return h
    }
    private func server(_ name: String, env: String, supported: String = "true") -> String {
        #"{"environmentId":"\#(env)","serverName":"The \#(name)","serverKey":"key-\#(name)","platform":"linux","access":null,"supported":\#(supported)}"#
    }

    /// Asks as the phone does when `@` opens: the list, and the paired machines' bots; `listFirst`: the list came before them, though asked after.
    private func at(_ own: FakePromptHost, _ peers: [(host: String, port: ChatPort)], machine: String = LOCAL_HOST) async throws -> (own: [WireValue], peers: [WireValue], listFirst: Bool) {
        let (e, s) = await served()
        e.chatPortOverride = own
        e.chatPeersOverride = peers
        let ch = EmbeddedChannel(), id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        let w = try #require(e.inputs.snapshot.workspaces.first { w in w.host == machine && w.agents.contains { structuredSessionId($0) != nil } })
        let key = try #require(w.agents.first { structuredSessionId($0) != nil }?.id)
        s.receive(id, #"{"id":"1","type":"chat.open","key":"\#(key)"}"#)
        _ = try await lines(ch) { ls in self.reply(ls, "1") != nil }
        s.receive(id, #"{"id":"p","type":"chat.mentionPeers","key":"\#(key)"}"#)
        s.receive(id, #"{"id":"m","type":"chat.mentions","key":"\#(key)"}"#)
        var got: [WireValue] = []
        for _ in 0..<4 where reply(got, "m") == nil || reply(got, "p") == nil { // each up to 5 s: a busy machine is slow
            let before = got
            got += try await lines(ch) { ls in self.reply(before + ls, "m") != nil && self.reply(before + ls, "p") != nil }
        }
        let order = got.compactMap { $0["type"]?.string == "reply" ? $0["id"]?.string : nil }
        s.closed(id)
        return (try #require(reply(got, "m")?["result"]?["bots"]?.array), try #require(reply(got, "p")?["result"]?["bots"]?.array), order.first == "m")
    }

    /// A chat on one machine is offered the bots of the two others: the server its machine is paired to, and a machine
    /// that is paired to it. One that never answers drops out and holds nothing up; one nobody paired is not offered.
    @Test func mentionsOfferTheBotsOfPairedMachines() async throws {
        let desk = bots("desk", avatar: "mascot:K2", servers: server("studio", env: "env-studio") + "," + server("away", env: "env-away"))
        let studio = bots("studio", avatar: "mascot:A1", servers: server("desk", env: "env-back"))
        let laptop = bots("laptop", avatar: "\u{1F33F}", servers: server("desk", env: "env-desk"))
        let away = bots("away", avatar: "mascot:B1"), stranger = bots("stranger", avatar: "mascot:B1")
        away.silent = true
        let r = try await at(desk, [("Studio", studio), ("Away", away), ("Laptop", laptop), ("Stranger", stranger)])
        #expect(r.own.map { $0["id"]?.string } == ["b-desk"] && r.own[0]["machine"] == nil && r.listFirst)
        #expect(r.peers.map { $0["address"]?.string } == ["bot:b-studio@env-studio", "bot:b-laptop@client:inst-laptop"])
        #expect(r.peers.map { $0["machine"]?.string } == ["Studio", "Laptop"])
        #expect(r.peers.map { $0["purpose"]?.string } == ["Minds studio", "Minds laptop"])
        #expect(r.peers[0]["avatar"]?["mascot"]?.string == "A1" && r.peers[1]["avatar"]?["text"]?.string == "\u{1F33F}")

        // From the other side the engine's own machine has the name the chat's machine knows it by, never "Local".
        let back = try await at(studio, [(LOCAL_HOST, desk)], machine: "Build server")
        #expect(back.peers.map { $0["address"]?.string } == ["bot:b-desk@env-back"] && back.peers[0]["machine"]?.string == "The desk")
    }

    /// An Orca without the pairing list, or one whose machine can't take asks, gives the chat's own bots alone.
    @Test func mentionsOfAnOlderOrcaAreItsOwnBots() async throws {
        let old = bots("old", avatar: "mascot:K2"), peer = bots("peer", avatar: "mascot:A1", servers: server("old", env: "env-old", supported: "false"))
        old.answers["pairedServerAsks.servers"] = nil
        let r = try await at(old, [("Peer", peer)])
        #expect(r.own.map { $0["name"]?.string } == ["Bot of old"] && r.peers.isEmpty)
    }

    /// The Android app's list to share into: every chat that takes messages, whatever the board shows, newest first.
    @Test func targetsListEveryChatThatTakesMessages() async throws {
        let (e, s) = await served()
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello"}"#)
        _ = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }
        s.receive(id, #"{"id":"f","type":"board.search","text":"nothing has this"}"#)
        func targets(_ n: String) async throws -> [String] {
            s.receive(id, #"{"id":"\#(n)","type":"chat.targets"}"#)
            let r = try #require(reply(try await lines(ch) { ls in self.reply(ls, n) != nil }, n)?["result"])
            #expect(r["loaded"] == .bool(true))
            let all = r["chats"]?.array ?? []
            #expect(all.allSatisfy { $0["title"]?.string?.isEmpty == false && $0["place"]?.string?.isEmpty == false && $0["machine"]?.string?.isEmpty == false })
            return all.compactMap { $0["id"]?.string }
        }
        let all = try await targets("1")
        let agents = e.inputs.snapshot.workspaces.flatMap(\.agents)
        let at = all.compactMap { k in agents.first { $0.id == k }?.updatedAt }
        #expect(all.count > 5 && at.count == all.count && at == at.sorted(by: >))
        // One of them turns out to be a group's member: it is answered in the group, so it is no target.
        let w = try #require(e.inputs.snapshot.workspaces.firstIndex { $0.agents.contains { $0.id == all[0] } })
        let a = try #require(e.inputs.snapshot.workspaces[w].agents.firstIndex { $0.id == all[0] })
        #expect(AndroidCenter.about(all[0], e.inputs)["takes"] as? Bool == true)
        e.inputs.snapshot.workspaces[w].agents[a].orcaSessionId = "bot-group-member-1"
        #expect(try await targets("2") == Array(all.dropFirst()))
        #expect(AndroidCenter.about(all[0], e.inputs)["takes"] == nil)
        // The page gets what a notification says of a chat, a yes or no too.
        let floating = try #require(e.inputs.snapshot.workspaces.firstIndex { $0.id != e.inputs.snapshot.workspaces[w].id && $0.bot == nil && !$0.agents.isEmpty })
        e.inputs.snapshot.workspaces[floating].floating = true
        #expect(AndroidCenter.shown(e.inputs.snapshot.workspaces[floating].agents[0].id, e.inputs)["floating"] == .bool(true))
        s.closed(id)
    }
}
