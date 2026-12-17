import Foundation
import Testing
@testable import AgentBoardCore

@Suite struct SourcesTests {
    @Test func cliAnswerParsing() {
        let ok = CliRunner.parseAnswer(stdout: Data(#"{"id":"x","ok":true,"result":{"a":1}}"#.utf8), stderr: Data())
        #expect(ok.json?["a"].int == 1)
        let bad = CliRunner.parseAnswer(stdout: Data(#"{"ok":false,"error":{"message":"nope"}}"#.utf8), stderr: Data())
        #expect(bad.error == "nope")
        let none = CliRunner.parseAnswer(stdout: Data(), stderr: Data("boom\n".utf8))
        #expect(none.error == "boom")
    }

    @Test func hostsComeFromEnvironmentList() {
        let hosts = hostsFromEnvironments(json(#"{"environments":[{"id":"1","name":"CachyOS"},{"id":"2","name":"local"}]}"#))
        #expect(hosts == [CliHost(env: "local", label: "Local"), CliHost(env: "CachyOS", label: "CachyOS", id: "1")])
    }

    @Test func orcadSshDeploymentsAreLeftOut() {
        let list = json(#"{"environments":[{"id":"1","name":"Mac","connectionDependency":"ssh-tunnel","orcadDeployment":{"localPort":42559,"remotePort":6768}},{"id":"2","name":"Mac Mini"}]}"#)
        #expect(hostsFromEnvironments(list).map(\.label) == ["Local", "Mac Mini"])
        #expect(hiddenEnvironments(list) == ["Mac"])
    }

    @Test func agentKindAndFieldsFromWorktreePs() {
        let chatA = agentFromCli(wsId: "H|w", json(chat("s1", state: "working", title: "T", updated: 5)))
        #expect(chatA.kind == .chat && chatA.state == .working && chatA.orcaSessionId == "s1" && chatA.updatedAt == 5)
        let term = agentFromCli(wsId: "H|w", json(#"{"paneKey":"tab:leaf","address":"term_abc","state":"waiting","stateStartedAt":9,"children":[{},{}]}"#))
        #expect(term.kind == .terminal && term.terminal == "term_abc" && term.background == ["unknown", "unknown"] && term.updatedAt == 9)
        #expect(term.id == "H|w|tab:leaf")
    }

    // Orca's child-work views: live ones count, settled ones don't, and a live one owned by a live one is nested
    // under it (counted once); one a settled agent owns still runs.
    @Test func liveChildWorkByKind() {
        let a = agentFromCli(wsId: "H|w", json(#"""
        {"paneKey":"tab:leaf","children":[
          {"id":"c1","kind":"agent","membership":"live","state":"working"},
          {"id":"c2","kind":"command","membership":"live","state":"working","parentChildWorkId":"c1"},
          {"id":"c3","kind":"command","membership":"live","state":"working"},
          {"id":"c4","kind":"monitor","membership":"live","state":"monitoring"},
          {"id":"c5","kind":"agent","membership":"settled","state":"done"},
          {"id":"c6","kind":"command","membership":"live","state":"working","parentChildWorkId":"c5"},
          {"id":"c7","kind":"command","membership":"settled","state":"done"}]}
        """#))
        #expect(a.background == ["agent", "command", "monitor", "command"])
    }

    @Test func hostFailureBecomesAnErrorLine() {
        let snap = snapshotFromCli([CliHostData(host: CliHost(env: "x", label: "Build server"), error: "timed out")])
        #expect(snap.errors == ["Build server: timed out"] && snap.workspaces.isEmpty)
    }

    @Test func floatingWorkspaceFromAgentShow() {
        let shows = [json(#"{"orcaSessionId":"f1","places":[{"paneKey":"structured-agent-session-f1:l","title":"Scratch chat","state":"waiting","updatedAt":7}]}"#),
                     json(#"{"places":[]}"#)]
        let w = floatingWorkspace(shows)
        #expect(w?.floating == true && w?.agents.count == 1 && w?.agents[0].title == "Scratch chat")
        #expect(w.map { !canCopyPath($0) } == true)
        #expect(floatingWorkspace([]) == nil)
    }

    @Test func missingParentIsMarked() {
        let hosts = [CliHost(env: "local", label: "Local")]
        let ps = json(#"{"worktrees":[{"worktreeId":"a","repo":"r","parentWorktreeId":"ghost","agents":[]}]}"#)
        let snap = snapshotFromCli([CliHostData(host: hosts[0], ps: ps)])
        #expect(snap.workspaces[0].parentId == nil && snap.workspaces[0].parentMissing)
    }
}
