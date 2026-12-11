import Foundation
import Testing
@testable import OrcaLink

@Suite struct WorkspaceAddressTests {
    static let env = WorkspaceAddress.Environment(id: "env-uuid", name: "CachyOS")

    func annotate(_ rows: [[String: Any]], env: WorkspaceAddress.Environment = env, install: String? = nil) -> [LinkJSON] {
        WorkspaceAddress.annotate(rows: rows, environment: env, localInstallationId: install).map { LinkJSON($0) }
    }

    @Test func addressPrefersIdentityThenId() {
        let out = annotate([
            ["worktreeId": "w1", "hostId": "local", "identity": ["key": "wt2:local:abc"]],
            ["worktreeId": "w2", "hostId": "runtime:env%20x"],
            ["worktreeId": "w3"],                                    // no host: unverifiable
            ["worktreeId": "w4", "hostId": "runtime:unresolved-owner", "identity": ["key": "k"]],
        ])
        #expect(out[0]["address"]["worktree"].string == "identity:wt2:local:abc")
        #expect(out[0]["address"]["environment"].string == "env-uuid")
        #expect(out[0]["environment"]["name"].string == "CachyOS")
        #expect(out[1]["address"]["worktree"].string == "id:w2")
        #expect(out[2]["address"].isNull && out[2]["addressUnavailable"].string == "unverifiable-row")
        #expect(out[3]["addressUnavailable"].string == "unverifiable-row")
    }

    @Test func foldersAndDuplicates() {
        let out = annotate([
            ["worktreeId": "folder:f1", "hostId": "local"],
            ["worktreeId": "folder:f2", "hostId": "local"], ["worktreeId": "folder:f2", "hostId": "local"],
            ["worktreeId": "w9", "hostId": "local"], ["worktreeId": "w9", "hostId": "ssh:box"],
        ])
        #expect(out[0]["address"]["worktree"].string == "folder:f1")
        #expect(out[1]["addressUnavailable"].string == "duplicate-folder-id")
        #expect(out[3]["addressUnavailable"].string == "unverifiable-row")
    }

    @Test func parentsSameHostFolderAndCrossStore() {
        let out = annotate([
            ["worktreeId": "p", "hostId": "local", "identity": ["key": "pk"]],
            ["worktreeId": "c", "hostId": "local", "parentWorktreeId": "p"],
            ["worktreeId": "d", "hostId": "local", "workspaceLineage": ["parentWorkspaceKey": "folder:f"]],
            ["worktreeId": "e", "hostId": "local", "crossStoreParent": ["parent": ["installationId": "mac", "workspaceKey": "worktree:x1"]]],
            ["worktreeId": "f", "hostId": "local", "crossStoreParent": ["parent": ["installationId": "elsewhere", "workspaceKey": "worktree:x2"]]],
            ["worktreeId": "g", "hostId": "local"],
        ], install: "mac")
        #expect(out[1]["parent"]["selector"].string == "id:p")
        #expect(out[1]["parent"]["address"]["worktree"].string == "identity:pk") // the listed parent's own selector
        #expect(out[2]["parent"]["selector"].string == "folder:f")
        #expect(out[3]["parent"]["environment"]["name"].string == "local" && out[3]["parent"]["selector"].string == "id:x1")
        #expect(out[4]["parent"]["state"].string == "unknown-environment" && out[4]["parent"]["environment"].isNull)
        #expect(out[5]["parent"].isNull)
    }

    @Test func oneOffConnectionHasNoAddress() {
        let out = annotate([["worktreeId": "w", "hostId": "local"]], env: .init(id: nil, name: nil))
        #expect(out[0]["address"].isNull && out[0]["addressUnavailable"].string == "one-off-connection")
    }

    @Test func shellQuoting() {
        #expect(WorkspaceAddress.shellQuote("CachyOS") == "CachyOS")
        #expect(WorkspaceAddress.shellQuote("My Host") == "'My Host'")
        #expect(WorkspaceAddress.shellQuote("it's") == "'it'\\''s'")
    }
}
