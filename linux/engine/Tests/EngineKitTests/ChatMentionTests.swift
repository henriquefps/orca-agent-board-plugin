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
        #expect(bots[1]["avatar"]?["kind"]?.string == "emoji" && m["chats"] == .bool(true))

        s.receive(id, #"{"id":"c","type":"chat.mentionChats","key":"\#(key)","botId":"bot-researcher"}"#)
        let chats = reply(try await lines(ch) { ls in self.reply(ls, "c") != nil }, "c")?["result"]?["chats"]?.array ?? []
        #expect(chats.first?["home"] == .bool(true) && chats.count == 3)

        s.receive(id, #"{"id":"f","type":"chat.mentionFiles","key":"\#(key)","query":"totals"}"#)
        let paths = reply(try await lines(ch) { ls in self.reply(ls, "f") != nil }, "f")?["result"]?["paths"]?.strings
        #expect(paths == ["src/checkout/totals.ts"])
        s.closed(id)
    }
}
