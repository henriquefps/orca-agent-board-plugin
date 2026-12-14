import Foundation
import Testing
@testable import AgentBoardLink
@testable import OrcaLink

@Suite struct KeychainRepinTests {
    @Test func onlyTeamSignedBuildsMoveItemsOnce() {
        #expect(!KeychainRepin.needed("board:local", team: nil, done: [:]), "local or ad-hoc signing: never")
        #expect(!KeychainRepin.needed("board:local", team: "", done: [:]))
        #expect(KeychainRepin.needed("board:local", team: "Q38GR3BZZ2", done: [:]))
        #expect(!KeychainRepin.needed("board:local", team: "Q38GR3BZZ2", done: ["board:local": "Q38GR3BZZ2"]), "once per item")
        #expect(KeychainRepin.needed("board:local", team: "NEWTEAM", done: ["board:local": "Q38GR3BZZ2"]), "again for another team")
        #expect(KeychainRepin.needed("board:env-2", team: "Q38GR3BZZ2", done: ["board:local": "Q38GR3BZZ2"]))
    }

    @Test func testsRunUnsignedOrWithoutATeam() {
        // `swift test` binaries are ad-hoc signed: the move never runs there, so it can't touch real items.
        #expect(KeychainRepin.teamId == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ORCALINK_SKIP_KEYCHAIN_TESTS"] != "1"))
    func recreateKeepsTheCredential() throws {
        let store = CredentialStore(service: "dev.hfps.agent-board.test.\(UUID().uuidString.prefix(8))")
        let c = HostCredential(name: "t", endpoint: "ws://127.0.0.1:9", hostPublicKeyB64: "AAAA", deviceToken: "not-a-real-token",
                               pairedDeviceId: "d", runtimeId: "r")
        try store.save(c)
        defer { try? store.delete("t") }
        try store.recreate(c)
        let back = try store.load("t")
        #expect(back.endpoint == c.endpoint && back.deviceToken == c.deviceToken && back.pairedDeviceId == "d")
        #expect(try store.names() == ["t"])
    }
}
