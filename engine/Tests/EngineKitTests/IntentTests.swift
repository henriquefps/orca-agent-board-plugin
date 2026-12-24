import AgentBoardCore
import Foundation
import Testing
@testable import EngineKit

/// Intents through `Engine.handle`, with a fake CLI (the reads) and a fake `OrcaOpening`.
@MainActor
@Suite struct IntentTests {
    func loaded(prefs: [String: PrefValue] = [PrefKey.floatingChats: .bool(false)], opener: FakeOpener = FakeOpener()) async -> (Engine, Sink, MemoryPrefsStorage) {
        let (e, sink, storage) = makeEngine(prefs: prefs, opener: opener)
        await e.refresh()
        return (e, sink, storage)
    }

    func card(_ e: Engine, title: String) -> (agent: String, ws: String)? {
        for w in e.inputs.snapshot.workspaces { for a in w.agents where a.title == title { return (a.id, w.id) } }
        return nil
    }

    @Test func helloSaysTheVersions() {
        let (e, _, _) = makeEngine()
        let h = WireValue.parse(Data(e.hello().utf8))
        #expect(h?["type"] == .string("hello") && h?["protocol"] == .int(1) && h?["engine"] == .string(ENGINE_VERSION))
    }

    @Test func theFirstStateIsFullThenOnlyWhatChanged() async throws {
        let (e, sink, _) = await loaded()
        let fullLine = try #require(e.emit(full: true))
        let full = try #require(WireValue.parse(Data(fullLine.utf8)))
        #expect(full["full"] == .bool(true))
        for k in ["header", "board", "machines", "profiles", "settings", "tray"] { #expect(full[k] != nil, "missing \(k)") }
        #expect(full["tray"]?["count"] == .int(1))
        #expect(e.emit() == nil)
        e.handle(#"{"type":"board.search","text":"zzz"}"#)
        let partLine = try #require(e.emit())
        let part = try #require(WireValue.parse(Data(partLine.utf8)))
        #expect(part["full"] == .bool(false), "\(partLine.prefix(300))")
        #expect(part["board"] != nil && part["header"] != nil)
        #expect(part["settings"] == nil && part["machines"] == nil && part["profiles"] == nil)
        #expect((part["seq"]?.int ?? 0) > (full["seq"]?.int ?? 0))
        _ = sink
    }

    @Test func malformedAndUnknownIntentsGetStructuredErrors() async {
        let (e, sink, _) = await loaded()
        e.handle(#"{"id":"1","type":"no.such"}"#)
        e.handle(#"{"id":"2"}"#)
        e.handle(#"{"id":"3","type":"board.setView","view":"grid"}"#)
        e.handle(#"{"id":"4","type":"board.setView"}"#)
        e.handle("not json")
        #expect(sink.reply("1")?["error"]?["code"] == .string("unknown_intent"))
        #expect(sink.reply("2")?["error"]?["code"] == .string("bad_request"))
        #expect(sink.reply("3")?["error"]?["code"] == .string("bad_request"))
        #expect(sink.reply("4")?["error"]?["message"] == .string("view must be a string."))
        #expect(e.handle(#"{"type":"quit"}"#) == false)
    }

    @Test func boardIntentsChangeTheViewAndThePersistedFilters() async {
        let (e, sink, storage) = await loaded()
        e.handle(#"{"id":"1","type":"board.setView","view":"projects"}"#)
        #expect(e.inputs.view == .projects && sink.reply("1")?["ok"] == .bool(true))
        e.handle(#"{"type":"board.togglePill","key":"needsMe"}"#)
        #expect(e.prefs.filters.needsMe && decodeFilters(storage.data(PrefKey.filters)).needsMe)
        e.handle(#"{"id":"2","type":"board.togglePill","key":"review"}"#)
        #expect(sink.reply("2")?["ok"] == .bool(false))
        e.handle(#"{"type":"board.setRecentDays","days":3}"#)
        #expect(e.prefs.filters.recent && e.prefs.filters.recentDays == 3)
        e.handle(#"{"id":"3","type":"board.setRecentDays","days":5}"#)
        #expect(sink.reply("3")?["error"]?["code"] == .string("bad_request"))
        e.handle(#"{"type":"board.toggleGroup","key":"github.com/acme/shop"}"#)
        #expect(e.prefs.closedGroups == ["github.com/acme/shop"])
        e.handle(#"{"type":"board.toggleAll"}"#)
        #expect(e.prefs.closedGroups.isEmpty)
        e.handle(#"{"type":"board.setGroup","key":"x","open":false}"#)
        #expect(e.prefs.closedGroups == ["x"])
        e.handle(#"{"id":"4","type":"board.setHost","host":"Nowhere"}"#)
        #expect(sink.reply("4")?["error"]?["code"] == .string("not_found"))
        e.handle(#"{"type":"board.setHost","host":"Local"}"#)
        #expect(e.prefs.host == "Local" && storage.string(PrefKey.host) == "Local")
    }

    @Test func openingAChatSelectsItsTabAndToastsTheTruth() async throws {
        let opener = FakeOpener()
        let (e, sink, storage) = await loaded(opener: opener)
        let c = try #require(card(e, title: "Pick a provider"))
        e.handle(#"{"id":"o1","type":"agent.open","workspaceId":"\#(c.ws)","agentId":"\#(c.agent)"}"#)
        let r = try #require(await awaitReply(sink, "o1"))
        #expect(r["result"]?["opened"] == .bool(true) && r["result"]?["activate"] == .bool(true))
        #expect(opener.calls == ["reveal r1::/src/shop", "tab agent-session:s1"])
        #expect(sink.of("toast").last?["text"] == .string("Opened in Orca: shop/main") && sink.of("toast").last?["tone"] == .string("success"))
        #expect(storage.strings(PrefKey.recentOpened) == [recentKey(agent: c.agent)])

        // Orca switched to the workspace but could not select the tab: a warning, not "opened".
        opener.tab = .failed(code: "x", message: "no such tab")
        e.handle(#"{"id":"o2","type":"agent.open","workspaceId":"\#(c.ws)","agentId":"\#(c.agent)"}"#)
        let r2 = try #require(await awaitReply(sink, "o2"))
        #expect(r2["result"]?["opened"] == .bool(false))
        #expect(sink.of("toast").last?["tone"] == .string("warning"))

        e.handle(#"{"id":"o3","type":"agent.open","workspaceId":"nope"}"#)
        #expect(await awaitReply(sink, "o3")?["error"]?["code"] == .string("not_found"))
    }

    @Test func aTerminalAgentIsRevealedAndBringToFrontFollowsTheSetting() async throws {
        let opener = FakeOpener()
        let (e, sink, _) = await loaded(prefs: [PrefKey.floatingChats: .bool(false), PrefKey.bringOrcaToFront: .bool(false)], opener: opener)
        let w = try #require(e.inputs.snapshot.workspaces.first { $0.name == "cart" })
        e.handle(#"{"id":"t","type":"agent.open","workspaceId":"\#(w.id)"}"#)
        let r = try #require(await awaitReply(sink, "t"))
        #expect(r["result"]?["opened"] == .bool(true) && r["result"]?["activate"] == .bool(false))
        #expect(opener.calls == ["reveal r1::/src/wt/cart"])
    }

    @Test func renameNeedsOrcaLinkAndANonEmptyTitle() async throws {
        let (e, sink, _) = await loaded()
        let c = try #require(card(e, title: "Pick a provider"))
        e.handle(#"{"id":"r1","type":"agent.rename","agentId":"\#(c.agent)","title":"New"}"#)
        let r = try #require(await awaitReply(sink, "r1"))
        #expect(r["error"]?["code"] == .string("unavailable"))
        e.handle(#"{"id":"r2","type":"agent.rename","agentId":"missing","title":"New"}"#)
        #expect(await awaitReply(sink, "r2")?["error"]?["code"] == .string("not_found"))
    }

    @Test func markReadClearsTheFlagAndTheChatsAndToasts() async throws {
        let opener = FakeOpener()
        let (e, sink, _) = await loaded(opener: opener)
        let w = try #require(e.inputs.snapshot.workspaces.first { $0.name == "main" })
        e.handle(#"{"id":"m","type":"agent.markRead","workspaceId":"\#(w.id)"}"#)
        #expect(await awaitReply(sink, "m")?["ok"] == .bool(true))
        #expect(opener.calls == ["read structured-agent-session-s1:leaf-s1"])
        #expect(sink.of("toast").last?["text"] == .string("Marked shop/main read"))
    }

    @Test func quietMarkReadRepliesWithoutAToast() async throws {
        let opener = FakeOpener()
        let (e, sink, _) = await loaded(opener: opener)
        let w = try #require(e.inputs.snapshot.workspaces.first { $0.name == "main" })
        e.handle(#"{"id":"m","type":"agent.markRead","workspaceId":"\#(w.id)","quiet":true}"#)
        #expect(await awaitReply(sink, "m")?["ok"] == .bool(true))
        #expect(opener.calls.count == 1 && sink.of("toast").isEmpty)
    }

    @Test func markReadWarnsWhenTheChatsStayUnread() async throws {
        let opener = FakeOpener()
        opener.readError = "Local is not connected over OrcaLink"
        let (e, sink, _) = await loaded(opener: opener)
        let w = try #require(e.inputs.snapshot.workspaces.first { $0.name == "main" })
        e.handle(#"{"id":"m","type":"agent.markRead","workspaceId":"\#(w.id)"}"#)
        #expect(await awaitReply(sink, "m")?["ok"] == .bool(true))
        #expect(sink.of("toast").last?["text"] == .string("Marked shop/main read, but its chats stay unread: Local is not connected over OrcaLink"))
        #expect(sink.of("toast").last?["tone"] == .string("warning"))
    }

    @Test func theSwitcherListsAndOpens() async throws {
        let opener = FakeOpener()
        let (e, sink, _) = await loaded(opener: opener)
        e.handle(#"{"id":"s","type":"switcher.query","text":""}"#)
        let entries = try #require(sink.reply("s")?["result"]?["entries"]?.array)
        #expect(entries.first?["section"] == .string("needsYou") && entries.first?["title"] == .string("Pick a provider"))
        let key = try #require(entries.first?["key"]?.string)
        e.handle(#"{"id":"c","type":"switcher.choose","key":"\#(key)"}"#)
        #expect(await awaitReply(sink, "c")?["result"]?["opened"] == .bool(true))
        #expect(e.prefs.recentOpened.first == key)
        e.handle(#"{"id":"q","type":"switcher.query","text":"zzzz"}"#)
        #expect(sink.reply("q")?["result"]?["empty"] == .string("Nothing matches “zzzz”."))
        e.handle(#"{"id":"p","type":"switcher.choose","key":"project:Local|github.com/acme/shop"}"#)
        #expect(await awaitReply(sink, "p")?["ok"] == .bool(true))
    }

    @Test func profilesAndSettings() async throws {
        let (e, sink, storage) = await loaded()
        e.handle(#"{"id":"1","type":"profiles.save","profiles":[{"name":"Work","members":["github.com/acme/shop"]},{"id":"p2","name":"Home"}]}"#)
        let ids = try #require(sink.reply("1")?["result"]?["ids"]?.strings)
        #expect(ids.count == 2 && ids[1] == "p2" && e.prefs.profiles.map(\.name) == ["Work", "Home"])
        e.handle(#"{"id":"3","type":"profiles.set","profile":"p2"}"#)
        #expect(sink.reply("3")?["ok"] == .bool(true))
        #expect(e.prefs.activeProfile == "p2" && storage.string(PrefKey.activeProfile) == "p2")
        e.handle(#"{"type":"profiles.toggleMember","profile":"p2","key":"github.com/acme/shop"}"#)
        #expect(e.prefs.profiles[1].members == ["github.com/acme/shop"])
        e.handle(#"{"type":"profiles.save","profiles":[{"name":"Only"}]}"#)
        #expect(e.prefs.activeProfile == "")
        e.handle(#"{"id":"2","type":"profiles.save","profiles":[{"name":"  "}]}"#)
        #expect(sink.reply("2")?["error"]?["code"] == .string("bad_request"))

        e.handle(#"{"type":"settings.set","key":"zoom","value":113}"#)
        #expect(e.prefs.zoom == 110 && storage.int(PrefKey.zoom) == 110)
        e.handle(#"{"id":"z","type":"settings.zoom","action":"in"}"#)
        #expect(sink.reply("z")?["result"]?["zoom"] == .int(125))
        e.handle(#"{"type":"settings.set","key":"hidden","value":["agent","time"]}"#)
        #expect(e.prefs.hidden == [.agent, .time])
        e.handle(#"{"id":"h","type":"settings.set","key":"hidden","value":["nope"]}"#)
        #expect(sink.reply("h")?["error"]?["code"] == .string("bad_request"))
        e.handle(#"{"type":"settings.set","key":"notifyNeedsYou","value":true}"#)
        #expect(e.prefs.notifyNeedsYou && storage.bool(PrefKey.notifyNeedsYou) == true)
        e.handle(#"{"id":"w","type":"settings.set","key":"minWidth","value":10}"#)
        #expect(sink.reply("w")?["error"]?["code"] == .string("bad_request"))
        e.handle(#"{"id":"u","type":"settings.set","key":"alwaysOnTop","value":true}"#)
        #expect(sink.reply("u")?["error"]?["code"] == .string("bad_request"))
    }

    @Test func aChatThatStartsNeedingYouNotifiesWhenAsked() async throws {
        let waiting = fakePs
        let calm = fakePs.replacingOccurrences(of: #""state":"waiting""#, with: #""state":"done""#)
        let (e, sink, _) = makeEngine(prefs: [PrefKey.floatingChats: .bool(false), PrefKey.notifyNeedsYou: .bool(true)], ps: calm)
        await e.refresh()
        #expect(sink.of("notify").isEmpty)
        // The next read finds the chat waiting.
        e.apply(snapshotFromCli([CliHostData(host: CliHost(env: "local", label: LOCAL_HOST), ps: JSON.parse(Data(waiting.utf8)), repos: [])]))
        let n = try #require(sink.of("notify").first)
        #expect(n["title"] == .string("Pick a provider") && n["body"] == .string("needs you"))
    }

    @Test func machinesWithoutOrcaLink() async {
        let (e, sink, _) = await loaded()
        e.handle(#"{"id":"1","type":"machines.list"}"#)
        let hosts = sink.reply("1")?["result"]?["hosts"]?.array
        #expect(hosts?.map { $0["label"] } == [.string("Local")])
        e.handle(#"{"id":"2","type":"machines.pair","key":"local"}"#)
        #expect(await awaitReply(sink, "2")?["error"]?["code"] == .string("not_found"))
        e.handle(#"{"id":"3","type":"machines.add","name":"X","login":"nologin"}"#)
        #expect(await awaitReply(sink, "3")?["error"]?["code"] == .string("bad_request"))
    }
}
