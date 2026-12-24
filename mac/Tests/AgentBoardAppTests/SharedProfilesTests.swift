import AgentBoardCore
import Foundation
import Testing
@testable import AgentBoard

/// The phone's engine on this Mac files a project into the app's profiles: the running app takes it, and its own next
/// change keeps it.
@Suite struct SharedProfilesTests {
    @MainActor @Test func aProjectFiledFromThePhoneShowsInTheRunningApp() async throws {
        let domain = "dev.hfps.agent-board-tests.\(UUID().uuidString)", d = UserDefaults(suiteName: domain)!
        func defaults(_ args: String...) { _ = Shell.run("/usr/bin/defaults", args, timeout: 10) }
        defer { defaults("delete", domain); unlink("\(NSHomeDirectory())/Library/Preferences/\(domain).plist") }
        let app = Prefs(d)
        app.profiles = [BoardProfile(id: "p", name: "Work", members: [])]
        // Another process, as the engine is.
        let filed = try JSONEncoder().encode([BoardProfile(id: "p", name: "Work", members: ["github.com/acme/shop"])])
        defaults("write", domain, "profiles", "-data", filed.map { String(format: "%02x", $0) }.joined())
        for _ in 0..<50 where app.profiles[0].members.isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
        #expect(app.profiles[0].members == ["github.com/acme/shop"])
        app.profiles[0].name = "Shop"
        #expect(BoardPrefs.load(UserDefaultsPrefs(d)).profiles == [BoardProfile(id: "p", name: "Shop", members: ["github.com/acme/shop"])])
    }
}
