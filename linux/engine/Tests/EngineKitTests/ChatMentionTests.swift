import Foundation
import NIOEmbedded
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
        #expect(bots.map { $0["name"]?.string } == ["Researcher", "Release Watcher"] && bots[0]["purpose"]?.string?.isEmpty == false)
        #expect(bots[1]["avatar"]?["mascot"]?.string == "A1" && bots[1]["avatar"]?["rim"] == .bool(true) && m["chats"] == .bool(true))

        s.receive(id, #"{"id":"c","type":"chat.mentionChats","key":"\#(key)","botId":"bot-researcher"}"#)
        let chats = reply(try await lines(ch) { ls in self.reply(ls, "c") != nil }, "c")?["result"]?["chats"]?.array ?? []
        #expect(chats.first?["home"] == .bool(true) && chats.count == 3)

        s.receive(id, #"{"id":"f","type":"chat.mentionFiles","key":"\#(key)","query":"totals"}"#)
        let paths = reply(try await lines(ch) { ls in self.reply(ls, "f") != nil }, "f")?["result"]?["paths"]?.strings
        #expect(paths == ["src/checkout/totals.ts"])
        s.closed(id)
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
