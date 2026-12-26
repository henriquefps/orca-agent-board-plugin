import Foundation
import OrcaLink
import Testing
@testable import EngineKit

/// `usage.accounts`, the phone's usage sheet, against invented `accounts.list` answers in Orca's shapes.
@MainActor
@Suite struct AccountsTests {
    nonisolated static let now = Date().timeIntervalSince1970 * 1000

    nonisolated static func reading(_ id: String?, used: Double, resetsIn: Double = 3_600_000, ago: Double) -> [String: Any] {
        ["provider": "claude", "status": "ok", "updatedAt": now - ago, "session": ["usedPercent": used, "windowMinutes": 300, "resetsAt": now + resetsIn],
         "usageMetadata": ["readingAccount": ["accountId": id ?? NSNull(), "runtime": "host"] as [String: Any]]]
    }

    private func ask(_ hosts: [AccountHost], refresh: Bool = false) async throws -> WireValue {
        let (e, sink, _) = makeEngine()
        e.accountHostsOverride = hosts
        e.handle(#"{"id":"1","type":"usage.accounts","refresh":\#(refresh)}"#)
        return try #require(await awaitReply(sink, "1")?["result"])
    }

    @Test func twoComputersOnOneAccountAreOneCardWithTheNewestReading() async throws {
        let r = try await ask([
            // The saved account in use here, by the name someone gave it; another one saved beside it.
            AccountHost(host: "Desk") { _ in LinkJSON([
                "claude": ["accounts": [["id": "a", "email": "me@example.com", "organizationUuid": "o1", "displayName": "Work"],
                                        ["id": "b", "email": "me@example.com", "organizationUuid": "o2"]], "activeAccountId": "a"] as [String: Any],
                "rateLimits": ["claude": Self.reading("a", used: 10, ago: 600_000),
                               "inactiveClaudeAccounts": [["accountId": "b", "rateLimits": Self.reading("b", used: 90, ago: 5_000)] as [String: Any]]] as [String: Any]]) },
            // The same login as the agent's own there.
            AccountHost(host: "Server") { _ in LinkJSON([
                "claude": ["accounts": [Any](), "systemDefaultEmail": "Me@example.com", "systemDefaultOrganizationUuid": "o1"] as [String: Any],
                "rateLimits": ["claude": Self.reading(nil, used: 25, ago: 60_000)]]) },
        ])
        let cards = try #require(r["accounts"]?.array)
        try #require(cards.count == 2, "one e-mail in two organizations is two accounts")
        #expect(cards[0]["account"]?["displayName"]?.string == "Work")
        #expect(cards[0]["computers"]?.array?.map { $0["host"]?.string } == ["Desk", "Server"])
        #expect(cards[0]["windows"]?.array?.first?["usedPercent"]?.double == 25)
        #expect(cards[1]["computers"]?.array?.map { $0["active"]?.bool } == [false])
        #expect(cards[1]["windows"]?.array?.first?["usedPercent"]?.double == 90)
        #expect(r["missing"]?.array?.isEmpty == true)
    }

    @Test func aComputerThatGivesNoUsageComesWithItsReason() async throws {
        let r = try await ask([
            AccountHost(host: "Laptop", down: "Offline") { _ in throw RPCError(code: "never", message: "asked while offline") },
            AccountHost(host: "Old") { _ in throw RPCError(code: "forbidden", message: "no") },
            AccountHost(host: "Empty") { _ in LinkJSON(["claude": ["accounts": [Any]()], "rateLimits": ["claude": ["provider": "claude", "status": "unavailable", "updatedAt": Self.now]]]) },
            // The refresh takes too long: what the computer had still shows.
            AccountHost(host: "Slow") { refresh in
                if refresh { throw RPCError(code: "runtime_timeout", message: "slow") }
                return LinkJSON(["claude": ["accounts": [Any](), "systemDefaultEmail": "me@example.com"] as [String: Any], "rateLimits": ["claude": Self.reading(nil, used: 40, ago: 0)]])
            },
        ], refresh: true)
        #expect(r["accounts"]?.array?.compactMap { $0["computers"]?.array?.first?["host"]?.string } == ["Slow"])
        #expect(r["missing"]?.array?.map { "\($0["host"]?.string ?? ""): \($0["reason"]?.string ?? "")" } == [
            "Laptop: Offline", "Old: This computer's Orca doesn't show account usage to paired devices.", "Empty: No account signed in."])
    }

    @Test func aWindowWhoseResetPassedReadsEmptyAndAKeyPaysPerUse() async throws {
        let r = try await ask([
            AccountHost(host: "Desk") { _ in LinkJSON(["claude": ["accounts": [Any](), "systemDefaultEmail": "me@example.com"] as [String: Any],
                                                       "rateLimits": ["claude": Self.reading(nil, used: 97, resetsIn: -1000, ago: 7_200_000)]]) },
            AccountHost(host: "Server") { _ in LinkJSON(["claude": ["accounts": [Any](), "systemDefaultEmail": "me@example.com"] as [String: Any],
                "rateLimits": ["claude": ["provider": "claude", "status": "unavailable", "updatedAt": Self.now, "error": "API key",
                                          "usageMetadata": ["apiKeyBilling": true, "attemptedAccount": ["accountId": NSNull(), "runtime": "host"] as [String: Any]] as [String: Any]] as [String: Any]]]) },
        ])
        let cards = try #require(r["accounts"]?.array)
        try #require(cards.count == 2, "a key's bill is not the account's plan")
        #expect(cards[0]["windows"]?.array?.first?["usedPercent"]?.double == 0 && cards[0]["windows"]?.array?.first?["resetsAt"]?.double == nil)
        #expect(cards[1]["payPerUse"]?.bool == true && cards[1]["account"]?["kind"]?.string == "billing")
    }
}
