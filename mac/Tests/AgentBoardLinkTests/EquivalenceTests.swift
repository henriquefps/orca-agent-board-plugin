import Foundation
import Testing
@testable import AgentBoardCore
@testable import AgentBoardLink
@testable import OrcaLink

/// Snapshot equivalence on recorded answers (`Fixtures/recorded-hosts.json`): two real hosts' `worktree.ps` and
/// `repo.list` over OrcaLink, and the CLI's `worktree ps` / `repo list` at the same moment, anonymized (every id,
/// path, name and text is a consistent hash). OrcaLink's rows, annotated as the CLI annotates them, must build the
/// very same `BoardSnapshot`.
@Suite struct EquivalenceTests {
    static let fixture: [String: Any] = {
        let url = Bundle.module.url(forResource: "recorded-hosts", withExtension: "json", subdirectory: "Fixtures")!
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }()

    static func part(_ host: String, _ key: String) -> [String: Any] { (fixture[host] as! [String: Any])[key] as! [String: Any] }
    static var installationId: String { fixture["localInstallationId"] as! String }
    static var cachyEnvironment: WorkspaceAddress.Environment {
        let e = (fixture["cachy"] as! [String: Any])["environment"] as! [String: Any]
        return .init(id: e["id"] as? String, name: e["name"] as? String)
    }

    static let localHost = CliHost(env: "local", label: LOCAL_HOST)
    static var cachyHost: CliHost { CliHost(env: "CachyOS", label: "CachyOS", id: cachyEnvironment.id) }

    static func viaLink(_ host: String, _ h: CliHost, _ env: WorkspaceAddress.Environment, installation: String?) -> CliHostData {
        var ps = part(host, "link")
        let rows = ps["worktrees"] as! [[String: Any]]
        ps["worktrees"] = WorkspaceAddress.annotate(rows: rows, environment: env, localInstallationId: installation)
        return CliHostData(host: h, ps: JSON(ps), repos: reposFromCli(host: h.label, JSON(part(host, "reposLink"))))
    }

    static func viaCli(_ host: String, _ h: CliHost) -> CliHostData {
        CliHostData(host: h, ps: JSON(part(host, "cli")), repos: reposFromCli(host: h.label, JSON(part(host, "reposCli"))))
    }

    @Test func fixtureHasTheInterestingCases() {
        let local = Self.part("local", "link")["worktrees"] as! [[String: Any]]
        let cachy = Self.part("cachy", "link")["worktrees"] as! [[String: Any]]
        #expect(local.count >= 20 && cachy.count >= 5)
        #expect(local.contains { $0["parentWorktreeId"] is String })
        #expect(local.contains { ($0["worktreeId"] as? String)?.hasPrefix("folder:") == true })
        #expect(local.contains { $0["botHome"] != nil || $0["bot"] != nil })
        #expect(cachy.contains { $0["crossStoreParent"] is [String: Any] })
        #expect((local + cachy).contains { $0["linkedPR"] is [String: Any] })
    }

    @Test func oneHostBuildsTheSameSnapshot() {
        let a = snapshotFromCli([Self.viaCli("local", Self.localHost)])
        let b = snapshotFromCli([Self.viaLink("local", Self.localHost, .local, installation: Self.installationId)])
        let report = SnapshotDiff.compare(cli: a, link: b)
        #expect(report.clean, "\(report.lines)")
        #expect(report.workspaces == a.workspaces.count && report.agents > 20)
        #expect(a == b)
    }

    /// A host that sends workflows' phases and finished work: the board's rows stay the same, and so does what its one
    /// reader of chat streams (the suggested replies) takes from a frame that carries them.
    @Test func aHostThatSendsWorkflowsAndFinishedWorkBuildsTheSameSnapshot() throws {
        let run: [String: Any] = ["id": "w", "providerId": "w", "kind": "workflow", "description": "Review", "state": "working", "membership": "live", "firstObservedAt": 1, "observedAt": 2,
                                  "workflow": ["phases": [["index": 1, "title": "Check", "total": 2, "done": 1, "failed": 1, "queued": 0]], "agents": [Any]()]]
        let sent: [String: Any] = ["state": "monitoring", "children": [run], "finishedRuns": [run], "lastSendAt": 3]
        var ps = Self.part("local", "link")
        ps["worktrees"] = WorkspaceAddress.annotate(rows: ps["worktrees"] as! [[String: Any]], environment: .local, localInstallationId: Self.installationId).map { row in
            var row = row
            if let agents = row["agents"] as? [[String: Any]] { row["agents"] = agents.map { $0.merging(["backgroundTasks": sent]) { $1 } } }
            return row
        }
        let h = Self.localHost
        let with = snapshotFromCli([CliHostData(host: h, ps: JSON(ps), repos: reposFromCli(host: h.label, JSON(Self.part("local", "reposLink"))))])
        #expect(with == snapshotFromCli([Self.viaLink("local", h, .local, installation: Self.installationId)]))

        let frame: [String: Any] = ["type": "batch", "batch": ["items": [Any](), "working": false], "promptSuggestion": ["id": "p1", "text": "Now read it"]]
        #expect(SuggestionFrame.parse(LinkJSON(frame.merging(["backgroundTasks": sent]) { $1 })) == SuggestionFrame.parse(LinkJSON(frame)))
        // The Mac board's connection asks for none of it.
        #expect(!OrcaLinkConnection.Options().clientCapabilities.contains { $0.contains("background-task") })
    }

    @Test func twoHostsWithCrossHostParentsBuildTheSameSnapshot() {
        let a = snapshotFromCli([Self.viaCli("local", Self.localHost), Self.viaCli("cachy", Self.cachyHost)])
        let b = snapshotFromCli([Self.viaLink("local", Self.localHost, .local, installation: Self.installationId),
                                 Self.viaLink("cachy", Self.cachyHost, Self.cachyEnvironment, installation: Self.installationId)])
        let report = SnapshotDiff.compare(cli: a, link: b)
        #expect(report.clean, "\(report.lines)")
        #expect(a == b)
        // The remote chats whose parent lives on this Mac found it.
        #expect(b.workspaces.contains { $0.host == "CachyOS" && $0.parentId?.hasPrefix("\(LOCAL_HOST)|") == true })
    }

    @Test func annotationMatchesTheCliRowByRow() {
        for (host, env) in [("local", WorkspaceAddress.Environment.local), ("cachy", Self.cachyEnvironment)] {
            let rows = Self.part(host, "link")["worktrees"] as! [[String: Any]]
            let cli = Dictionary(uniqueKeysWithValues: (Self.part(host, "cli")["worktrees"] as! [[String: Any]]).map { ($0["worktreeId"] as! String, $0) })
            for r in WorkspaceAddress.annotate(rows: rows, environment: env, localInstallationId: Self.installationId) {
                let c = cli[r["worktreeId"] as! String]!
                for k in ["environment", "address", "parent", "addressUnavailable"] {
                    #expect(Self.canon(r[k]) == Self.canon(c[k]), "\(host) \(k)")
                }
            }
        }
    }

    static func canon(_ v: Any?) -> String {
        let data = try? JSONSerialization.data(withJSONObject: v ?? NSNull(), options: [.sortedKeys, .fragmentsAllowed])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "?"
    }

    @Test func withoutThisMacsInstallationRemoteParentsAreUnknown() {
        let rows = Self.part("cachy", "link")["worktrees"] as! [[String: Any]]
        let annotated = WorkspaceAddress.annotate(rows: rows, environment: Self.cachyEnvironment, localInstallationId: nil)
        let cross = annotated.filter { $0["crossStoreParent"] is [String: Any] }
        #expect(!cross.isEmpty)
        #expect(cross.allSatisfy { ($0["parent"] as? [String: Any])?["state"] as? String == "unknown-environment" })
    }

    @Test func aDifferenceIsFoundAndRedacted() {
        let a = snapshotFromCli([Self.viaCli("local", Self.localHost)])
        var b = a
        let secret = "Rotate the production signing keys tonight"
        b.workspaces[0].agents[0].title = secret
        b.workspaces[1].unread.toggle()
        let r = SnapshotDiff.compare(cli: a, link: b)
        #expect(!r.clean && r.differCount == 2)
        #expect(r.fields["agent.title"]?.differ == 1 && r.fields["ws.unread"]?.differ == 1)
        let text = r.lines.joined(separator: "\n")
        #expect(!text.contains("Rotate") && !text.contains("signing") && text.contains("text("))
        #expect(!text.contains(a.workspaces[0].path))
    }

    @Test func onlyPersistingDifferencesCount() {
        let a = snapshotFromCli([Self.viaCli("local", Self.localHost)])
        var moved = a; moved.workspaces[0].lastAt += 1
        var bug = a; bug.workspaces[2].kanban = "nonsense"
        var both = bug; both.workspaces[0].lastAt += 5
        let first = SnapshotDiff.compare(cli: a, link: both)
        let second = SnapshotDiff.compare(cli: a, link: bug)
        let kept = first.persisting(in: second)
        #expect(first.differCount == 2 && kept.differCount == 1 && kept.fields["ws.kanban"]?.differ == 1)
        #expect(SnapshotDiff.compare(cli: a, link: moved).persisting(in: SnapshotDiff.compare(cli: a, link: a)).clean)
        // The same field of the same chat differing with other values the second time is an agent at work.
        var movedAgain = a; movedAgain.workspaces[0].lastAt += 2
        #expect(SnapshotDiff.compare(cli: a, link: moved).persisting(in: SnapshotDiff.compare(cli: a, link: movedAgain)).clean)
    }

    @Test func floatingChatsFromAgentShowMatch() {
        // `agent.show` over OrcaLink answers what `orca agent show --json` prints as its result: the same mapping.
        let show = #"{"kind":"chat","orcaSessionId":"f1","places":[{"agent":"claude","paneKey":"structured-agent-session-f1:l","state":"waiting","title":"T","updatedAt":7,"lastAssistantMessage":"M"}]}"#
        let viaLink = JSON(LinkJSON(JSONText.decodeObject(show)).raw)
        let viaCli = CliRunner.parseAnswer(stdout: Data(#"{"id":"x","ok":true,"result":\#(show)}"#.utf8), stderr: Data()).json!
        #expect(floatingWorkspace([viaLink]) == floatingWorkspace([viaCli]))
    }
}
