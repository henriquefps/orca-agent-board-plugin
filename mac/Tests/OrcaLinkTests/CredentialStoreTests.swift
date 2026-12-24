import Foundation
import Testing
@testable import OrcaLink

/// Round-trips a fake credential through the real Keychain under a throwaway service, then deletes it.
/// Set ORCALINK_SKIP_KEYCHAIN_TESTS=1 where no login keychain is available (CI).
@Suite struct CredentialStoreTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ORCALINK_SKIP_KEYCHAIN_TESTS"] != "1"))
    func saveLoadListDelete() throws {
        let store = CredentialStore(service: "dev.hfps.agent-board.link.tests.\(UUID().uuidString)")
        defer { try? store.delete("alpha"); try? store.delete("beta") }
        let a = HostCredential(name: "alpha", endpoint: "ws://127.0.0.1:1", hostPublicKeyB64: Base64.encode(V.bobPk),
                               deviceToken: "not-a-real-token", pairedDeviceId: "d1", pairedAt: Date(timeIntervalSince1970: 1_800_000_000))
        try store.save(a)
        try store.save(HostCredential(name: "beta", endpoint: "ws://127.0.0.1:2", hostPublicKeyB64: a.hostPublicKeyB64, deviceToken: "x"))
        #expect(try store.load("alpha") == a)
        var updated = a
        updated.aes256Gcm = true
        try store.save(updated)
        #expect(try store.load("alpha").aes256Gcm == true)
        #expect(try store.names() == ["alpha", "beta"])
        try store.delete("alpha")
        #expect(throws: CredentialStoreError.self) { try store.load("alpha") }
        #expect(try store.names() == ["beta"])
    }

    /// The phone's notification key: a second one made at each start would cut every subscribed phone off.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ORCALINK_SKIP_KEYCHAIN_TESTS"] != "1"))
    func aKeyIsReadBackAsSaved() throws {
        let service = "dev.hfps.agent-board.push.tests.\(UUID().uuidString)", store = CredentialStore(service: service)
        defer { try? store.delete("vapid") }
        #expect(try store.loadText(account: "vapid") == nil)
        try store.saveText("first", account: "vapid", label: "Orca Agents test")
        try store.saveText("second", account: "vapid", label: "Orca Agents test")
        #expect(try CredentialStore(service: service).loadText(account: "vapid") == "second")
    }
}
