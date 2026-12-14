import Foundation
import Testing
@testable import AgentBoardCore

/// Opening an agent (moved from the Mac app's BoardStore in 0.10.5): which calls, in which order, and the toast.
@Suite struct OpeningTests {
    /// Records each call; answers as told.
    final class FakeOrca: OrcaOpening, @unchecked Sendable {
        let lock = NSLock()
        var calls: [String] = []
        var revealOK = true
        var focusOK = true
        var tabOK = true
        var activateOK = true
        /// Overrides `tabOK` when set.
        var tabOutcome: TabSelectOutcome?
        func note(_ s: String) { lock.withLock { calls.append(s) } }
        func reveal(_ t: RevealTarget) async -> RevealOutcome {
            let focus = t.tabId == "agent-board-focus"
            note(focus ? "focus" : "reveal")
            return (focus ? focusOK : revealOK) ? .navigated : .notNavigated("not found")
        }
        func selectTab(_ r: ChatTabRequest, in w: BoardWorkspace) async -> TabSelectOutcome {
            note("tab:\(r.navigation)")
            return tabOutcome ?? (tabOK ? .selected : .failed(code: "not_connected", message: "down"))
        }
        func activateWorktree(env: String, selector: String) async -> Bool { note("activate:\(selector)"); return activateOK }
        var readError: String?
        func readChats(_ r: ChatReadRequest, in w: BoardWorkspace) async -> String? {
            note("read:\(w.env):\(r.paneKeys.joined(separator: ","))"); return readError
        }
    }

    let chat = BoardAgent(id: "a", orcaSessionId: "sess-a", paneKey: "structured-agent-session-sess-a:leaf-1", kind: .chat)
    let term = BoardAgent(id: "t", paneKey: "tab-1:leaf-1", kind: .terminal)
    func local(_ agents: [BoardAgent]) -> BoardWorkspace {
        BoardWorkspace(id: "Local|r::/w", worktreeId: "r::/w", selector: "id:r::/w", repo: "shop", name: "main", agents: agents)
    }
    func remote(_ agents: [BoardAgent]) -> BoardWorkspace {
        BoardWorkspace(id: "CachyOS|r::/srv/w", host: "CachyOS", env: "CachyOS", worktreeId: "r::/srv/w", environmentId: "env-1",
                       selector: "id:r::/srv/w", repo: "shop", name: "srv", agents: agents)
    }

    @Test func localChatSwitchesThenSelects() async {
        let o = FakeOrca()
        let r = await openAgent(chat, in: local([chat]), via: o)
        #expect(o.calls == ["focus", "tab:host"])
        #expect(r == OpenResult(opened: true, toast: BoardToast("Opened in Orca: shop/main", .success),
                                lastReveal: "session.tabs.activate: ok; reveal.navigated: true", activate: true))
    }

    @Test func remoteChatSelectsBeforeTheSwitch() async {
        let o = FakeOrca()
        let r = await openAgent(chat, in: remote([chat]), via: o)
        #expect(o.calls == ["tab:clients", "focus"])
        #expect(r.opened && r.toast.tone == .success)
    }

    /// A paired server that draws its desktops from its own layout (`layout.remoteClient.v1`): their windows pick their
    /// own tab, so the board only shows the workspace and says to pick the tab; never a false "Opened".
    @Test func remoteChatWhoseWindowPicksItsTabOnlySwitches() async {
        let o = FakeOrca(); o.tabOutcome = .windowPicksTab
        let r = await openAgent(chat, in: remote([chat]), via: o)
        #expect(o.calls == ["tab:clients", "focus"])
        #expect(r == OpenResult(opened: false, toast: BoardToast("Showed shop/srv; select the chat tab in Orca", .warning),
                                lastReveal: "session.tabs.activate: not sent (layout.remoteClient.v1); reveal.navigated: true",
                                activate: true))
    }

    @Test func tabNotSelectedIsAWarningButShown() async {
        let o = FakeOrca(); o.tabOK = false
        let r = await openAgent(chat, in: remote([chat]), via: o)
        #expect(!r.opened && r.activate)
        #expect(r.toast == BoardToast("Showed shop/srv; Orca could not select the chat tab", .warning))
    }

    @Test func tabSelectedButNotShown() async {
        let o = FakeOrca(); o.focusOK = false
        let r = await openAgent(chat, in: remote([chat]), via: o)
        #expect(!r.opened && r.activate)
        #expect(r.toast == BoardToast("Selected the chat tab, but Orca could not show shop/srv in this window", .warning))
    }

    @Test func neitherIsADangerAndNoActivation() async {
        let o = FakeOrca(); o.focusOK = false; o.tabOK = false
        let r = await openAgent(chat, in: remote([chat]), via: o)
        #expect(!r.opened && !r.activate && r.toast.tone == .danger)
        #expect(r.toast.text == "Could not open CachyOS agent in this window: reveal.navigated: false (not found)")
        // Not this computer's workspace: no `worktree activate`.
        #expect(!o.calls.contains { $0.hasPrefix("activate") })
    }

    @Test func localChatFallsBackToWorktreeActivate() async {
        let o = FakeOrca(); o.focusOK = false
        let r = await openAgent(chat, in: local([chat]), via: o)
        #expect(o.calls == ["focus", "activate:id:r::/w", "tab:host"])
        #expect(r.opened && r.lastReveal == "session.tabs.activate: ok; worktree activate")
    }

    @Test func terminalRevealsItsPane() async {
        let o = FakeOrca()
        let r = await openAgent(term, in: local([term]), via: o)
        #expect(o.calls == ["reveal"])
        #expect(r == OpenResult(opened: true, toast: BoardToast("Opened in Orca: shop/main", .success), lastReveal: "reveal.navigated: true", activate: true))
    }

    @Test func terminalRevealFailureTriesActivateThenFails() async {
        let o = FakeOrca(); o.revealOK = false
        var r = await openAgent(term, in: local([term]), via: o)
        #expect(r.opened && r.lastReveal == "worktree activate")
        o.activateOK = false
        r = await openAgent(term, in: local([term]), via: o)
        #expect(!r.opened && r.toast.tone == .danger && r.lastReveal == "reveal.navigated: false (not found)")
    }

    @Test func floatingTerminalSaysFloatingWorkspace() async {
        var w = local([term]); w.floating = true
        let r = await openAgent(term, in: w, via: FakeOrca())
        #expect(r.toast.text == "Opened in Orca: floating workspace")
    }

    @Test func noAgentActivatesLocallyOrFocusesRemotely() async {
        let o = FakeOrca()
        _ = await openAgent(nil, in: local([]), via: o)
        #expect(o.calls == ["activate:id:r::/w"])
        let o2 = FakeOrca()
        let r = await openAgent(nil, in: remote([]), via: o2)
        #expect(o2.calls == ["focus"] && r.opened && r.lastReveal == "reveal.navigated: true")
        let o3 = FakeOrca(); o3.focusOK = false
        let r3 = await openAgent(nil, in: remote([]), via: o3)
        #expect(r3 == OpenResult(opened: false, toast: BoardToast("Orca could not open this workspace.", .warning),
                                 lastReveal: "reveal.navigated: false (not found)", activate: false))
        var noTarget = remote([]); noTarget.worktreeId = ""
        let r4 = await openAgent(nil, in: noTarget, via: FakeOrca())
        #expect(r4.lastReveal == nil && r4.toast.tone == .warning)
    }

    @Test func recentKeyAndToastTiming() {
        let w = local([chat])
        #expect(openRecentKey(agent: chat, workspace: w) == "agent:a")
        #expect(openRecentKey(agent: nil, workspace: w) == "ws:Local|r::/w")
        #expect(openRecentKey(agent: chat, workspace: w, remember: "project:Local|k") == "project:Local|k")
        #expect(toastSeconds(.danger) == 6 && toastSeconds(.warning) == 3 && toastSeconds(.success) == 3)
    }
}
