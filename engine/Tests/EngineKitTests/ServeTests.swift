import AgentBoardCore
import Foundation
import NIOCore
import NIOEmbedded
import NIOHTTP1
import NIOWebSocket
import Testing
@testable import EngineKit

/// `--serve`: who gets in, which files, read-only settings, and each browser's own view.
@MainActor
@Suite struct ServeTests {
    static let owner = "owner@example.com"

    func headers(_ pairs: [(String, String)]) -> HTTPHeaders { HTTPHeaders(pairs) }

    @Test func onlyTheOwnersTailscaleLoginGetsIn() {
        let ok = headers([("Tailscale-User-Login", Self.owner), ("Host", "box.ts.net:8445")])
        #expect(ServeAccess.refusal(ok, owner: Self.owner, websocket: false) == nil)
        #expect(ServeAccess.refusal(headers([]), owner: Self.owner, websocket: false) != nil)
        #expect(ServeAccess.refusal(headers([("Tailscale-User-Login", "other@example.com")]), owner: Self.owner, websocket: false) != nil)
        #expect(ServeAccess.refusal(headers([("tailscale-user-login", Self.owner), ("Tailscale-User-Login", Self.owner)]), owner: Self.owner, websocket: false) != nil)
        #expect(ServeAccess.refusal(ok, owner: "", websocket: false) != nil)
        // A WebSocket must come from this site's own page.
        #expect(ServeAccess.refusal(ok, owner: Self.owner, websocket: true) != nil)
        var same = ok; same.add(name: "Origin", value: "https://box.ts.net:8445")
        #expect(ServeAccess.refusal(same, owner: Self.owner, websocket: true) == nil)
        var other = ok; other.add(name: "Origin", value: "https://evil.example")
        #expect(ServeAccess.refusal(other, owner: Self.owner, websocket: true) != nil)
    }

    @Test func servesOnlyThePwasFiles() throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(atPath: "\(dir)/web/icons", withIntermediateDirectories: true)
        try Data("<h1>board</h1>".utf8).write(to: URL(fileURLWithPath: "\(dir)/web/index.html"))
        try Data("svg".utf8).write(to: URL(fileURLWithPath: "\(dir)/web/icons/icon.svg"))
        try Data("secret".utf8).write(to: URL(fileURLWithPath: "\(dir)/secret.txt"))
        try FileManager.default.createDirectory(atPath: "\(dir)/avatars", withIntermediateDirectories: true)
        try Data("png".utf8).write(to: URL(fileURLWithPath: "\(dir)/avatars/0123456789abcdef.png"))
        let web = "\(dir)/web"
        #expect(Site.file("/", in: web) == "\(web)/index.html")
        #expect(Site.file("/icons/icon.svg", in: web) == "\(web)/icons/icon.svg")
        for bad in ["/../secret.txt", "/icons/../../secret.txt", "/%2e%2e/secret.txt", "/icons", "//etc/passwd", "/.hidden", "/a/b/c.js", "index.html"] {
            #expect(Site.file(bad, in: web) == nil, "\(bad)")
        }
        let site = Site(owner: Self.owner, webDir: web, avatarDir: "\(dir)/avatars", strings: Data("{}".utf8))
        let me = headers([("Tailscale-User-Login", Self.owner)])
        #expect(site.respond(method: .GET, uri: "/", headers: headers([])).status == .forbidden)
        #expect(site.respond(method: .GET, uri: "/?x=1", headers: me).status == .ok)
        #expect(site.respond(method: .POST, uri: "/", headers: me).status == .methodNotAllowed)
        #expect(site.respond(method: .GET, uri: "/ws", headers: me).status == .forbidden)
        #expect(site.respond(method: .GET, uri: "/avatars/0123456789abcdef.png", headers: me).type == "image/png")
        #expect(site.respond(method: .GET, uri: "/avatars/../secret.txt", headers: me).status == .notFound)
        #expect(site.respond(method: .GET, uri: "/strings.json", headers: me).body == Data("{}".utf8))
    }

    /// From Orca's `bots.list` to the phone: a bot's mascot arrives with its colour and a picture the phone can load; an
    /// id we have no picture of, and a colour that is not one, fall back.
    @Test func aBotsMascotReachesThePhone() async throws {
        let bots = [(##""avatar":"mascot:K2","avatarColor":"#c9b8e8""##, "Light"), (##""avatar":"mascot:A1","avatarColor":"#1f2126""##, "Dark"),
                    (##""avatar":"mascot:T1","avatarColor":"red""##, "Plain"), (##""avatar":"mascot:Z9","avatarColor":"#1f2126""##, "Newer")]
        func json(_ text: String) throws -> JSON { try #require(JSON.parse(Data(text.utf8))) }
        let list = try json("{\"bots\":[" + bots.map { #"{"id":"\#($1)","name":"\#($1)","folderWorkspaceId":"\#($1)",\#($0)}"# }.joined(separator: ",") + "]}")
        let ps = try json("{\"worktrees\":[" + bots.map { _, n in
            #"{"worktreeId":"folder:\#(n)","repo":"Bots","bot":"\#(n)","botHome":true,"displayName":"\#(n)","agents":[{"paneKey":"p\#(n)","orcaSessionId":"s\#(n)","state":"waiting","updatedAt":\#(Engine.clock)}]}"#
        }.joined(separator: ",") + "]}")
        let (e, s) = await served()
        e.inputs.snapshot = snapshotFromCli([CliHostData(host: try hostsFromEnvironments(json("{}"))[0], ps: ps, repos: [], bots: botsFromList(list))])
        let ch = EmbeddedChannel()
        s.receive(s.open(ch), #"{"type":"client.hello"}"#)
        let cards = try await lines(ch).compactMap { $0["board"]?["items"]?.array }.first ?? []
        func avatar(_ bot: String) -> WireValue? { cards.first { $0["profileKey"]?.string == "bot:\(bot)" }?["avatar"] }

        #expect(avatar("Light")?["mascot"]?.string == "K2" && avatar("Light")?["tile"]?.string == "#c9b8e8" && avatar("Light")?["rim"] == nil)
        #expect(avatar("Dark")?["mascot"]?.string == "A1" && avatar("Dark")?["tile"]?.string == "#1f2126" && avatar("Dark")?["rim"] == .bool(true))
        #expect(avatar("Plain")?["tile"]?.string == MASCOT_COLOR)
        #expect(avatar("Newer")?["kind"]?.string == "initial" && avatar("Newer")?["text"]?.string == "N" && avatar("Newer")?["mascot"] == nil)

        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../web").standardized.path
        let site = Site(owner: Self.owner, webDir: web, avatarDir: tempDir(), strings: Data())
        for file in MASCOT_IDS.flatMap({ [$0, "\($0)-rim"] }) {
            let r = site.respond(method: .GET, uri: "/mascots/\(file).webp", headers: headers([("Tailscale-User-Login", Self.owner)]))
            #expect(r.status == .ok && r.type == "image/webp" && r.body.count > 1000, "\(file)")
        }
    }

    @Test func readOnlySettingsNeverTouchTheFile() throws {
        let path = tempDir() + "/settings.json"
        try Data(#"{"host":"Local","refreshSeconds":5}"#.utf8).write(to: URL(fileURLWithPath: path))
        let before = try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
        let s = FilePrefsStorage(path: path, writes: [])
        var p = BoardPrefs.load(s)  // drops a gone key: in memory only
        let old = p
        p.host = "Mac Mini"
        p.save(changedFrom: old, to: s)
        #expect(s.string("host") == "Mac Mini")
        #expect(try String(contentsOfFile: path, encoding: .utf8) == #"{"host":"Local","refreshSeconds":5}"#)
        #expect(try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date == before)
    }

    @Test func aSavedViewWithMissingOrBadKeysTakesDefaults() throws {
        let v = try JSONDecoder().decode(ClientView.self, from: Data(#"{"view":"nope","search":3,"filters":{"running":true},"closedGroups":["a"]}"#.utf8))
        #expect(v.view == .list)
        #expect(v.search == "")
        #expect(v.filters.running && v.filters.hideIdle)
        #expect(v.closedGroups == ["a"])
    }

    // MARK: Browsers

    func served() async -> (Engine, Server) {
        _ = testSetup
        var o = Engine.Options()
        o.paths = testPaths(tempDir())
        o.demo = true
        o.poll = false
        let box = ServerBox()
        let e = Engine(storage: MemoryPrefsStorage([:]), send: { line in Task { @MainActor in box.server?.route(line) } }, options: o)
        let s = Server(engine: e)
        box.server = s
        e.inputs.mobileLinks = true
        e.fanout = { full in s.fanout(full: full) }
        await e.refresh()
        return (e, s)
    }

    /// The lines a browser got since the last call.
    func lines(_ ch: EmbeddedChannel, wait: UInt64 = 600_000_000) async throws -> [WireValue] {
        try await Task.sleep(nanoseconds: wait)
        var out: [WireValue] = []
        while let f = try ch.readOutbound(as: WebSocketFrame.self) {
            if let v = WireValue.parse(Data(String(buffer: f.data).utf8)) { out.append(v) }
        }
        return out
    }

    /// Lines until `done` holds for what arrived (or 5 s), so a slow machine doesn't fail on timing.
    func lines(_ ch: EmbeddedChannel, until done: ([WireValue]) -> Bool) async throws -> [WireValue] {
        var out: [WireValue] = []
        for _ in 0..<50 {
            out += try await lines(ch, wait: 100_000_000)
            if done(out) { break }
        }
        return out
    }

    /// The Bots tab: every bot whatever the browser's filters are, the one that asks with what it asks, its group and
    /// what a tap opens.
    @Test func aPhoneGetsEveryBotWhateverItsFilters() async throws {
        let (_, s) = await served()
        let ch = EmbeddedChannel()
        let id = s.open(ch)
        s.receive(id, #"{"type":"client.hello","view":{"search":"zzzz-nothing-matches","filters":{"hideBotHomes":true}}}"#)
        let state = try #require(try await lines(ch) { ls in ls.contains { $0["bots"] != nil } }.first { $0["bots"] != nil })
        #expect(state["board"]?["items"]?.array?.isEmpty == true)
        let bots = state["bots"]?["bots"]?.array ?? []
        func bot(_ name: String) throws -> WireValue { try #require(bots.first { $0["name"]?.string == name }) }
        #expect(bots.prefix(2).allSatisfy { $0["ask"] != nil } && bots.filter { $0["ask"] != nil }.count == 2, "the ones that ask come first")
        let price = try bot("Price Checker")
        #expect(price["state"]?.string == "needsYou" && price["ask"]?["more"]?.int == 1)
        #expect(price["ask"]?["text"]?.string?.hasPrefix("The two suppliers") == true, "the latest one that waits")
        #expect(price["ask"]?["open"]?["id"]?.string?.hasSuffix("|b-price-1") == true && price["ask"]?["open"]?["chat"] == .bool(true))
        #expect(price["home"]?["id"]?.string?.hasSuffix("|b-price-0") == true, "its Home Chat, though the list hides it")
        #expect(try bot("Morning Digest")["state"]?.string == "paused" && bot("Researcher")["state"]?.string == "working")
        let group = try #require(state["bots"]?["groups"]?.array?.first)
        #expect(group["name"]?.string == "Storefront helpers" && bots.filter { $0["group"] == group["key"] }.count == 3)
        s.closed(id)
    }

    @Test func eachBrowserKeepsItsOwnViewAndGetsItsOwnReplies() async throws {
        let (_, s) = await served()
        let a = EmbeddedChannel(), b = EmbeddedChannel()
        let ia = s.open(a), ib = s.open(b)
        s.receive(ia, #"{"type":"client.hello"}"#)
        s.receive(ib, #"{"type":"client.hello","view":{"view":"projects"}}"#)
        let firstA = try await lines(a) { ls in ls.contains { $0["board"] != nil } }
        let firstB = try await lines(b) { ls in ls.contains { $0["type"]?.string == "state" && $0["header"]?["view"]?.string == "projects" } }
        #expect(firstA.first?["type"]?.string == "hello")
        #expect(firstA.contains { $0["type"]?.string == "state" && $0["header"]?["view"]?.string == "list" })
        #expect(firstB.contains { $0["type"]?.string == "state" && $0["header"]?["view"]?.string == "projects" })
        // Cards carry what Orca mobile's link needs.
        let card = firstA.first { $0["board"] != nil }?["board"]?["items"]?.array?.first
        #expect(card?["mobile"]?["machine"]?.string != nil && card?["mobile"]?["worktreeId"]?.string != nil)
        // A bot's cards carry its Orca bot id (orca://bot/<id> needs no host id); other cards don't.
        let cards = firstA.first { $0["board"] != nil }?["board"]?["items"]?.array ?? []
        #expect(cards.contains { $0["mobile"]?["botId"]?.string != nil && $0["profileKey"]?.string?.hasPrefix("bot:") == true })
        #expect(!cards.contains { $0["mobile"]?["botId"] != nil && $0["profileKey"]?.string?.hasPrefix("bot:") == false })

        // A's search empties A's board only; the reply goes to A with A's own id.
        s.receive(ia, #"{"id":"7","type":"board.search","text":"zzzz-nothing-matches"}"#)
        let afterA = try await lines(a) { ls in
            ls.contains { $0["type"]?.string == "reply" && $0["id"]?.string == "7" }
                && ls.contains { $0["board"]?["empty"] != nil }
                && ls.contains { $0["type"]?.string == "client.view" }
        }
        let afterB = try await lines(b)
        #expect(afterA.contains { $0["type"]?.string == "reply" && $0["id"]?.string == "7" && $0["ok"] == .bool(true) })
        #expect(afterA.contains { $0["board"]?["empty"] != nil })
        #expect(afterA.contains { $0["type"]?.string == "client.view" && $0["view"]?["search"]?.string == "zzzz-nothing-matches" })
        #expect(!afterB.contains { $0["type"]?.string == "reply" })
        #expect(!afterB.contains { $0["board"]?["empty"] != nil })

        // What a browser may not do.
        for t in ["quit", "machines.pair", "settings.set", "profiles.save", "agent.open"] {
            s.receive(ib, #"{"id":"x","type":"\#(t)","key":"local"}"#)
            let r = try await lines(b).first { $0["type"]?.string == "reply" }
            #expect(r?["error"]?["code"]?.string == "unknown_intent", "\(t)")
        }
        s.closed(ia); s.closed(ib)
        #expect(s.count == 0)
    }

    @Test func aPhoneRenamesAChat() async throws {
        let (e, s) = await served()
        let id = try #require(e.inputs.snapshot.workspaces.flatMap(\.agents).first { $0.id.hasSuffix("|c-keys") }).id
        let a = EmbeddedChannel()
        let ia = s.open(a)
        s.receive(ia, #"{"type":"client.hello"}"#)
        s.receive(ia, #"{"id":"r","type":"agent.rename","agentId":"\#(id)","title":"Renamed from a phone"}"#)
        let r = try await lines(a) { ls in ls.contains { $0["type"]?.string == "reply" } }.first { $0["type"]?.string == "reply" }
        #expect(r?["ok"] == .bool(true))
        #expect(e.inputs.snapshot.workspaces.flatMap(\.agents).first { $0.id == id }?.title == "Renamed from a phone")
    }

    /// One project in no profile: its mark, the picker's count, the board with only it, and filing it from one phone, which
    /// every phone sees.
    @Test func aPhoneFilesTheProjectThatIsInNoProfile() async throws {
        let (e, s) = await served()
        let loose = "github.com/acme/legacy-importer"
        let others = profileCandidates(e.inputs.snapshot, []).map(\.key).filter { $0 != loose }
        e.updatePrefs { $0.profiles = [BoardProfile(id: "p", name: "Work", members: others), BoardProfile(id: "q", name: "Home")] }
        let a = EmbeddedChannel(), b = EmbeddedChannel()
        let ia = s.open(a), ib = s.open(b)
        let everything = #"{"type":"client.hello","view":{"view":"projects","filters":{"hideIdle":false}}}"#
        s.receive(ia, everything); s.receive(ib, everything)
        func marked(_ state: WireValue?) -> [String] {
            (state?["board"]?["items"]?.array ?? []).filter { $0["noProfile"] == .bool(true) }.compactMap { $0["key"]?.string }
        }
        for ch in [a, b] {
            let first = try await lines(ch) { ls in ls.contains { $0["board"] != nil } }.first { $0["board"] != nil }
            #expect(marked(first) == [loose] && first?["board"]?["items"]?.array?.count ?? 0 > 1)
            #expect(first?["profiles"]?["unfiled"]?.int == 1)
        }
        s.receive(ia, #"{"type":"profiles.set","profile":"no-profile"}"#)
        let only = try await lines(a) { ls in ls.contains { $0["profiles"]?["active"]?.string == "no-profile" } }.last { $0["board"] != nil }
        #expect(only?["board"]?["items"]?.array?.compactMap { $0["key"]?.string } == [loose] && only?["board"]?["unshown"] == nil)
        // Hidden by the search, it is still there to file.
        s.receive(ia, #"{"type":"board.search","text":"zzzz"}"#)
        let hidden = try await lines(a) { ls in ls.contains { $0["board"]?["unshown"] != nil } }.last { $0["board"] != nil }
        #expect(hidden?["board"]?["unshown"]?.array?.compactMap { $0["key"]?.string } == [loose])

        // Filed twice (a second tap on a stale row): it stays filed.
        for n in 1...2 { s.receive(ia, #"{"id":"\#(n)","type":"profiles.toggleMember","profile":"q","key":"\#(loose)","on":true}"#) }
        let afterA = try await lines(a) { ls in ls.contains { $0["profiles"]?["unfiled"]?.int == 0 } && ls.contains { $0["board"]?["empty"] != nil } }
        #expect(afterA.last { $0["board"] != nil }?["board"]?["empty"]?["kind"]?.string == "filed")
        let afterB = try await lines(b) { ls in ls.contains { $0["profiles"]?["unfiled"]?.int == 0 } && ls.contains { $0["board"] != nil } }
        #expect(afterB.contains { $0["board"] != nil } && marked(afterB.last { $0["board"] != nil }) == [])
        #expect(e.prefs.profiles[1].members == [loose])
        s.receive(ia, #"{"id":"3","type":"profiles.toggleMember","profile":"q","key":"made-up","on":true}"#)
        let refused = try await lines(a) { ls in ls.contains { $0["id"]?.string == "3" } }.first { $0["id"]?.string == "3" }
        #expect(refused?["ok"] == .bool(false) && e.prefs.profiles[1].members == [loose])
        s.closed(ia); s.closed(ib)
    }

    /// The phone's engine and the Linux app's share the settings file: what one files the other gets, neither loses the
    /// other's change, and a folder that gained its Git remote keeps its place.
    @Test func filingFromThePhoneReachesTheLinuxAppsSettings() async throws {
        _ = testSetup
        let path = tempDir() + "/settings.json"
        try Data(#"{"zoom":100,"profiles":[{"id":"p","name":"Work","members":["Local:/src/shop"]},{"id":"q","name":"Home","members":[]}]}"#.utf8).write(to: URL(fileURLWithPath: path))
        func engine(_ writes: Set<String>?) async -> Engine {
            var o = Engine.Options()
            o.paths = testPaths(tempDir()); o.cli = fakeCli(); o.poll = false; o.pullRequests = false
            let e = Engine(storage: FilePrefsStorage(path: path, writes: writes), send: { _ in }, options: o)
            await e.refresh()
            return e
        }
        func saved() -> BoardPrefs { BoardPrefs.load(FilePrefsStorage(path: path, writes: [])) }
        let app = await engine(nil), phone = await engine([PrefKey.profiles])
        #expect(saved().profiles[0].members == ["github.com/acme/shop"], "the folder's key became its remote")
        phone.handle(#"{"type":"profiles.toggleMember","profile":"q","key":"github.com/acme/shop","on":true}"#)
        phone.handle(#"{"type":"board.search","text":""}"#)
        phone.handle(#"{"type":"profiles.set","profile":"q"}"#)
        app.handle(#"{"type":"settings.set","key":"zoom","value":110}"#) // it has not read the phone's change yet
        #expect(saved().profiles[1].members == ["github.com/acme/shop"] && saved().zoom == 110)
        #expect(saved().activeProfile == "", "the phone's own view stays out of the file")
        app.handle(#"{"type":"profiles.toggleMember","profile":"p","key":"github.com/acme/shop"}"#)
        #expect(saved().profiles.map(\.members) == [[], ["github.com/acme/shop"]])
    }
    #if os(macOS)
    /// On a Mac the phone's engine shares the Mac app's own settings: it shows their profiles, what it files is saved there
    /// for the app, a change from the app is noticed, and nothing else of the app's is written.
    @Test func filingFromThePhoneReachesTheMacAppsSettings() async throws {
        _ = testSetup
        let domain = "dev.hfps.agent-board-tests.\(UUID().uuidString)"
        let app = UserDefaultsPrefs(UserDefaults(suiteName: domain)!)
        defer { shell("/usr/bin/defaults", ["delete", domain]); unlink("\(NSHomeDirectory())/Library/Preferences/\(domain).plist") }
        var p = BoardPrefs()
        p.zoom = 110
        p.profiles = [BoardProfile(id: "p", name: "Work", members: []), BoardProfile(id: "q", name: "Home", members: [])]
        p.save(changedFrom: BoardPrefs(), to: app)
        var o = Engine.Options()
        o.paths = testPaths(tempDir()); o.cli = fakeCli(); o.poll = false; o.pullRequests = false
        let settings = MacAppPrefs(domain: domain), e = Engine(storage: settings, send: { _ in }, options: o)
        await e.refresh()
        #expect(e.prefs.profiles.map(\.name) == ["Work", "Home"])
        e.handle(#"{"type":"profiles.toggleMember","profile":"q","key":"github.com/acme/shop","on":true}"#)
        e.handle(#"{"type":"profiles.set","profile":"q"}"#)
        #expect(BoardPrefs.load(app).profiles[1].members == ["github.com/acme/shop"])
        #expect(BoardPrefs.load(app).activeProfile == "" && BoardPrefs.load(app).zoom == 110)
        let before = settings.stamp
        shell("/usr/bin/defaults", ["write", domain, "zoom", "-int", "120"]) // another process, as the app is
        #expect(settings.stamp != before && settings.int(PrefKey.zoom) == 120)
    }

    private func shell(_ path: String, _ args: [String]) { _ = Shell.run(path, args, timeout: 10) }
    #endif
}
