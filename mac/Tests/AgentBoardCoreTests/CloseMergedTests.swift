import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct CloseMergedTests {
    let s = fixtureSnapshot()
    let cache = demoPrStatuses()
    var status: (BoardPr) -> PrStatus? { { [cache] in cache.status($0) } }

    @Test func candidatesNeedEveryPrMergedAndExcludeMainAndBots() {
        let names = s.workspaces.filter { isCloseCandidate($0, status: status) }.map(\.name).sorted()
        #expect(names == ["coupon-codes", "promo-banner", "refund-flow", "search-rewrite", "webhook-retries"])
        // The main worktree with a merged PR is never one; neither is a bot's home or a bot's work worktree.
        var main = ws(s, "main"); main.prs = [BoardPr(number: 49, url: "https://github.com/acme/web-shop/pull/49")]
        #expect(main.isMain && !isCloseCandidate(main, status: status))
        var work = ws(s, "search-rewrite"); work.workBot = "Researcher"
        #expect(!isCloseCandidate(work, status: status))
        var home = ws(s, "Researcher"); home.prs = main.prs
        #expect(!isCloseCandidate(home, status: status))
        // One open PR among merged ones keeps it; no PR at all too; an unknown state (gh silent) too.
        var mixed = ws(s, "promo-banner"); mixed.prs.append(BoardPr(number: 57, url: "https://github.com/acme/web-shop/pull/57"))
        #expect(!isCloseCandidate(mixed, status: status))
        var none = ws(s, "promo-banner"); none.prs = []
        #expect(!isCloseCandidate(none, status: status))
        #expect(!isCloseCandidate(ws(s, "search-rewrite"), status: { _ in nil }))
    }

    @Test func rowsFromTheUncommittedCheck() {
        let rows = closeRows(s, status: status, dirty: demoDirtyStates(s))
        #expect(rows.filter(\.eligible).map(\.ws.name) == ["promo-banner", "webhook-retries", "search-rewrite"].sorted {
            let p = ["promo-banner": "web-shop", "webhook-retries": "payments-api", "search-rewrite": "web-shop"]
            return "\(p[$0]!)/\($0)" < "\(p[$1]!)/\($1)"
        })
        #expect(rows.filter { !$0.eligible }.map(\.ws.name) == ["coupon-codes"], "can't verify: listed, not eligible")
        #expect(!rows.contains { $0.ws.name == "refund-flow" }, "uncommitted changes: not offered")
        #expect(rows.first { $0.ws.name == "promo-banner" }?.prNumbers == [47, 48])
        // Not checked yet: can't verify.
        #expect(closeRows(s, status: status, dirty: [:]).allSatisfy { !$0.eligible })
    }

    @Test func runningAgentBlocks() {
        var snap = s
        let i = snap.workspaces.firstIndex { $0.name == "search-rewrite" }!
        snap.workspaces[i].agents[0].state = .working
        let row = closeRows(snap, status: status, dirty: demoDirtyStates(snap)).first { $0.ws.name == "search-rewrite" }
        #expect(row?.eligible == false && row?.blocker == "an agent is still running")
    }

    @Test func scriptQuotesPathsAndParses() {
        let script = dirtyCheckScript(paths: ["/a b/it's", "/c"])
        #expect(script.contains(#"check 0 '/a b/it'\''s'"#) && script.contains("check 1 '/c'"))
        let out = "@0 clean\n@1 dirty 3\n@2 missing\n@3 error\nnoise\n@9 clean\n"
        let r = parseDirtyOutput(out, count: 5, host: "Local")
        #expect(r[0] == .clean && r[1] == .dirty(3))
        #expect(r[2] == .unknown("folder not found on Local") && r[3] == .unknown("not a Git worktree on Local"))
        #expect(r[4] == .unknown("could not check Local"), "no line: unknown, never clean")
    }

    @Test func scriptRunsOnRealGitFolders() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ab-dirty-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let clean = root.appendingPathComponent("clean repo"), dirty = root.appendingPathComponent("dirty")
        for d in [clean, dirty] {
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
            #expect(Shell.run("/usr/bin/git", ["-C", d.path, "init", "-q"]).ok)
        }
        try "x".write(to: dirty.appendingPathComponent("new.txt"), atomically: true, encoding: .utf8)
        let notGit = root.appendingPathComponent("plain")
        try fm.createDirectory(at: notGit, withIntermediateDirectories: true)
        let ws = [clean, dirty, notGit, root.appendingPathComponent("gone")].enumerated().map {
            BoardWorkspace(id: "w\($0.offset)", path: $0.element.path)
        }
        let r = DirtyChecker().check(ws)
        #expect(r["w0"] == .clean)
        #expect(r["w1"] == .dirty(1), "an untracked file counts")
        #expect(r["w2"] == .unknown("not a Git worktree on Local"))
        #expect(r["w3"] == .unknown("folder not found on Local"))
    }

    @Test func routesPerHost() {
        #expect(dirtyCheckRoute(BoardWorkspace(id: "a", path: "/x")) == .local)
        let remote = BoardWorkspace(id: "b", host: "CachyOS", env: "9e98", environmentId: "9e98", path: "/home/x", sshHost: "100.87.163.92")
        #expect(dirtyCheckRoute(remote) == .ssh("100.87.163.92"))
        var noSsh = remote; noSsh.sshHost = nil
        #expect(dirtyCheckRoute(noSsh) == .none("no SSH address for CachyOS"))
        var win = remote; win.host = "Winboat"; win.path = "C:/Users/h/orca/x"
        #expect(dirtyCheckRoute(win) == .none("can't check a Windows host (Winboat)"))
        let env = json(#"{"name":"CachyOS","preferredEndpointId":"b","endpoints":[{"id":"a","endpoint":"ws://10.0.0.1:1"},{"id":"b","endpoint":"ws://100.87.163.92:6768"}]}"#)
        #expect(sshHostOf(environment: env) == "100.87.163.92")
        #expect(hostsFromEnvironments(json(#"{"environments":[\#(String(decoding: try! JSONSerialization.data(withJSONObject: env.raw!), as: UTF8.self))]}"#))[1].sshHost == "100.87.163.92")
    }

    @Test func checkerUsesOneCallPerHostAndTreatsSshFailureAsUnknown() {
        let calls = LockedBox<[DirtyCheckRoute]>([])
        let checker = DirtyChecker(runner: { route, script in
            calls.mutate { $0.append(route) }
            if case .ssh = route { return ShellResult(status: 255, stdout: "", stderr: "Permission denied (publickey)") }
            let n = script.components(separatedBy: "\ncheck ").count - 1
            return ShellResult(status: 0, stdout: (0..<n).map { "@\($0) clean" }.joined(separator: "\n"), stderr: "")
        })
        let ws = [BoardWorkspace(id: "l1", path: "/a"), BoardWorkspace(id: "l2", path: "/b"),
                  BoardWorkspace(id: "r1", host: "Winboat", env: "c5", environmentId: "c5", path: "/x", sshHost: "1.2.3.4"),
                  BoardWorkspace(id: "r2", host: "Winboat", env: "c5", environmentId: "c5", path: "/y", sshHost: "1.2.3.4")]
        let r = checker.check(ws)
        #expect(calls.value == [.local, .ssh("1.2.3.4")])
        #expect(r["l1"] == .clean && r["l2"] == .clean)
        #expect(r["r1"] == .unknown("can't reach Winboat over SSH") && r["r2"] == r["r1"])
    }

    @Test func removeCommandIsExact() {
        let w = ws(s, "webhook-retries")
        #expect(removeArgs(w) == ["worktree", "rm", "--worktree", "identity:wt2:local:b-hooks", "--force", "--environment", "env-1"])
        #expect(removeArgs(ws(s, "search-rewrite"))?.suffix(2) == ["--environment", "local"])
        #expect(removeArgs(BoardWorkspace(id: "x")) == nil)
    }

    @Test func recheckKeepsOnlyConfirmedAndStillClean() {
        let ids = ["Local|repo-shop::/home/dev/wt/promo-banner", "Local|repo-shop::/home/dev/wt/old-search", "Local|ghost"]
        var dirty = demoDirtyStates(s)
        dirty["Local|repo-shop::/home/dev/wt/old-search"] = .dirty(4)
        let r = recheck(confirmed: ids, s, status: status, dirty: dirty)
        #expect(r.go.map(\.name) == ["promo-banner"], "webhook-retries is eligible but was not confirmed")
        #expect(r.skipped["Local|repo-shop::/home/dev/wt/old-search"] == "4 uncommitted changes now")
        #expect(r.skipped["Local|ghost"] == "no longer listed by Orca")
        #expect(closeSummaryText(closed: 1, skipped: 2, failed: 0) == "1 worktree closed · 2 skipped")
    }
}
