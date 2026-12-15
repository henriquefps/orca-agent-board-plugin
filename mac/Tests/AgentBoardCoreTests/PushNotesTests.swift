import Foundation
import Testing
@testable import AgentBoardCore

/// Phone notifications: which card changes notify, once each, and their text.
@Suite struct PushNotesTests {
    func snapshot() -> BoardSnapshot {
        var s = BoardSnapshot()
        s.projects = ["k": "Shop"]
        s.workspaces = [
            BoardWorkspace(id: "w1", host: "Mac Mini", project: "k", repo: "shop", name: "feat",
                           agents: [BoardAgent(id: "w1|a1", state: .working, title: "Fix it", last: "Reading the tests")]),
            BoardWorkspace(id: "w2", project: "k", repo: "shop", name: "main", agents: [BoardAgent(id: "w2|a2", state: .working, title: "Build")]),
            BoardWorkspace(id: "w3", project: "k", repo: "shop", name: "term",
                           agents: [BoardAgent(id: "w3|t", kind: .terminal, state: .working, title: "Shell")]),
        ]
        return s
    }

    @Test func kinds() {
        let w = BoardWorkspace(id: "w", project: "k", repo: "r", name: "n")
        #expect(pushKind(BoardAgent(id: "a", state: .waiting), w) == .needsYou)
        #expect(pushKind(BoardAgent(id: "a", state: .blocked), w) == .needsYou)
        #expect(pushKind(BoardAgent(id: "a", state: .done, outcome: "failure"), w) == .failed)
        #expect(pushKind(BoardAgent(id: "a", state: .done, interrupted: true), w) == .failed)
        #expect(pushKind(BoardAgent(id: "a", state: .done, unread: true), w) == .finished)
        #expect(pushKind(BoardAgent(id: "a", kind: .terminal, state: .done, unread: true), w) == nil)
        #expect(pushKind(BoardAgent(id: "a", state: .working), w) == nil)
        #expect(pushKind(BoardAgent(id: "a", state: .done), w) == nil)
    }

    @Test func oneNotePerStateChange() {
        var s = snapshot()
        var watch = PushWatch()
        #expect(watch.update(s).isEmpty, "the first snapshot only sets the baseline")
        s.workspaces[0].agents[0].state = .waiting
        s.workspaces[0].agents[0].last = "May I run\n  `rm -rf build`?"
        let notes = watch.update(s)
        #expect(notes.map(\.cardId) == ["w1|a1"])
        #expect(notes.first?.kind == .needsYou)
        #expect(notes.first?.title == "Fix it")
        #expect(notes.first?.body == "needs you · Shop · Mac Mini\nMay I run `rm -rf build`?")
        // The same state again: nothing, however many reads.
        #expect(watch.update(s).isEmpty)
        #expect(watch.update(s).isEmpty)
        // A machine that does not answer drops its cards for a read; coming back is not a change.
        var gone = s; gone.workspaces.removeFirst()
        #expect(watch.update(gone).isEmpty)
        #expect(watch.update(s).isEmpty)
        // Answered, then asks again: a new notification.
        s.workspaces[0].agents[0].state = .working
        #expect(watch.update(s).isEmpty)
        s.workspaces[0].agents[0].state = .blocked
        #expect(watch.update(s).map(\.kind) == [.needsYou])
        // Failed and finished; a terminal finishing unread says nothing.
        s.workspaces[1].agents[0].state = .done; s.workspaces[1].agents[0].outcome = "failure"
        s.workspaces[2].agents[0].state = .done; s.workspaces[2].agents[0].unread = true
        #expect(watch.update(s).map(\.kind) == [.failed])
        s.workspaces[1].agents[0].outcome = nil; s.workspaces[1].agents[0].unread = true
        let fin = watch.update(s)
        #expect(fin.map(\.kind) == [.finished] && fin.first?.body.hasPrefix("finished · Shop · Local") == true)
        // A new card that already needs you notifies.
        s.workspaces.append(BoardWorkspace(id: "w4", project: "k", repo: "shop", name: "new", agents: [BoardAgent(id: "w4|n", state: .waiting, title: "New")]))
        #expect(watch.update(s).map(\.cardId) == ["w4|n"])
    }

    @Test func prefsFilterAndDefaults() throws {
        let d = PushPrefs()
        #expect(d.wants(.needsYou) && d.wants(.failed) && !d.wants(.finished))
        let only = PushPrefs(needsYou: false, finished: true, failed: false)
        #expect(!only.wants(.needsYou) && only.wants(.finished) && !only.wants(.failed))
        // Missing keys take the defaults (a phone sends what it has).
        let decoded = try JSONDecoder().decode(PushPrefs.self, from: Data(#"{"finished":true}"#.utf8))
        #expect(decoded == PushPrefs(needsYou: true, finished: true, failed: true))
    }

    /// "Which chats": top-level and bots follow the kinds, children only when they fail by default, and the profile.
    @Test func whichChats() throws {
        var s = BoardSnapshot()
        s.workspaces = [
            BoardWorkspace(id: "top", project: "shop", repo: "shop", name: "main", agents: [BoardAgent(id: "top|a", state: .working)]),
            BoardWorkspace(id: "bot", project: BOTS_PROJECT, repo: "", name: "Home", bot: "Watch", agents: [BoardAgent(id: "bot|a", state: .working)]),
            BoardWorkspace(id: "kid", project: "shop", repo: "shop", name: "worker", parentId: "top", agents: [BoardAgent(id: "kid|a", state: .working)]),
            BoardWorkspace(id: "far", project: "blog", repo: "blog", name: "main", agents: [BoardAgent(id: "far|a", state: .working)]),
        ]
        var watch = PushWatch()
        _ = watch.update(s)
        for i in s.workspaces.indices { s.workspaces[i].agents[0].state = .done; s.workspaces[i].agents[0].unread = true }
        let finished = watch.update(s)
        #expect(finished.map(\.group) == [.topLevel, .bot, .child, .topLevel])
        #expect(finished.map(\.member) == ["shop", "bot:Watch", "shop", "blog"])
        for i in s.workspaces.indices { s.workspaces[i].agents[0].interrupted = true }
        let failed = watch.update(s)
        #expect(failed.map(\.kind) == [.failed, .failed, .failed, .failed])
        func ids(_ p: PushPrefs, _ notes: [PushNote], _ profiles: [BoardProfile] = []) -> [String] {
            notes.filter { p.wants($0, profiles: profiles) }.map(\.cardId)
        }
        // Defaults: finished is off; a child only when it fails.
        #expect(ids(PushPrefs(), finished).isEmpty)
        #expect(ids(PushPrefs(), failed) == ["top|a", "bot|a", "kid|a", "far|a"])
        let fin = PushPrefs(finished: true)
        #expect(ids(fin, finished) == ["top|a", "bot|a", "far|a"])
        // A failing child notifies even with Failed off for the others; Like the others and Never.
        #expect(ids(PushPrefs(failed: false), failed) == ["kid|a"])
        #expect(ids(PushPrefs(finished: true, children: .all), finished) == ["top|a", "bot|a", "kid|a", "far|a"])
        #expect(ids(PushPrefs(children: .never), failed) == ["top|a", "bot|a", "far|a"])
        // Top-level and bots off.
        #expect(ids(PushPrefs(topLevel: false, bots: false), failed) == ["kid|a"])
        // Only the current profile's projects: on with a profile filters; off, All, or a deleted profile does not.
        let profiles = [BoardProfile(id: "p", name: "Shop", members: ["shop", "bot:Watch"])]
        #expect(ids(PushPrefs(onlyProfile: true, profile: "p"), failed, profiles) == ["top|a", "bot|a", "kid|a"])
        #expect(ids(PushPrefs(onlyProfile: false, profile: "p"), failed, profiles).count == 4)
        #expect(ids(PushPrefs(onlyProfile: true, profile: ""), failed, profiles).count == 4)
        #expect(ids(PushPrefs(onlyProfile: true, profile: "gone"), failed, profiles).count == 4)
        // A subscription saved before these keys gets the defaults; an unknown choice too.
        let old = try JSONDecoder().decode(PushPrefs.self, from: Data(#"{"needsYou":true,"finished":false,"failed":true}"#.utf8))
        #expect(old == PushPrefs() && old.topLevel && old.bots && old.children == .failed && !old.onlyProfile)
        let odd = try JSONDecoder().decode(PushPrefs.self, from: Data(#"{"children":"sometimes","bots":false,"profile":"p","onlyProfile":true}"#.utf8))
        #expect(odd == PushPrefs(bots: false, onlyProfile: true, profile: "p"))
    }

    @Test func shortening() {
        #expect(pushShorten("a\n\n b ") == "a b")
        let long = String(repeating: "x", count: 300)
        #expect(pushShorten(long).count == 160 && pushShorten(long).hasSuffix("…"))
        #expect(pushShorten("short", 10) == "short")
    }
}
