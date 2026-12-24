import AgentBoardCore
import Foundation
import Testing
@testable import EngineKit

@Suite struct PlatformTests {
    @Test func xdgFoldersAndTheirDefaults() {
        let set = LinuxPlatform.paths(env: ["XDG_CONFIG_HOME": "/c", "XDG_CACHE_HOME": "/k", "XDG_STATE_HOME": "/s"], home: "/home/me")
        #expect(set.settingsFile == "/c/agent-board/settings.json")
        #expect(set.avatarDir == "/k/agent-board/avatars")
        #expect(set.logFile == "/s/agent-board/engine.log")
        // Unset or relative values fall back to the spec's defaults.
        let none = LinuxPlatform.paths(env: ["XDG_CONFIG_HOME": "relative"], home: "/home/me")
        #expect(none.settingsFile == "/home/me/.config/agent-board/settings.json")
        #expect(none.avatarDir == "/home/me/.cache/agent-board/avatars")
        #expect(none.logFile == "/home/me/.local/state/agent-board/engine.log")
    }

    #if os(macOS)
    /// The real binary with a home of its own: its files are where macOS keeps an app's, and nothing lands in `~/.config`.
    @Test func aMacsFilesAreInItsLibrary() async throws {
        let home = tempDir(), p = MacPlatform.paths(env: ["XDG_CONFIG_HOME": "/c"], home: home)
        #expect(p.config == "\(home)/Library/Application Support/agent-board" && p.avatarDir == "\(home)/Library/Caches/agent-board/avatars")
        final class Here {}
        let built = Bundle(for: Here.self).bundleURL.deletingLastPathComponent()
        let engine = Process(), web = tempDir()
        try Data().write(to: URL(fileURLWithPath: web + "/index.html"))
        engine.executableURL = built.appendingPathComponent("agent-board-engine")
        engine.arguments = ["--serve", "\(Int.random(in: 20_000..<60_000))", "--demo", "--web", web]
        engine.environment = ["CFFIXED_USER_HOME": home, "AGENT_BOARD_OWNER": "me@example.com"]
        engine.standardError = FileHandle.nullDevice
        try engine.run()
        defer { engine.terminate() }
        let log = "\(home)/Library/Logs/agent-board/serve.log"
        for _ in 0..<100 where (try? String(contentsOfFile: log, encoding: .utf8))?.contains("serving on") != true { try await Task.sleep(nanoseconds: 100_000_000) }
        #expect(try String(contentsOfFile: log, encoding: .utf8).contains("serving on"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: home) == ["Library"])
    }
    #endif

    @Test func avatarFilesAreNamedByTheirKey() throws {
        let dir = tempDir() + "/avatars"
        let c = AvatarCache(dir: dir)
        let a = c.path("Local|bot-1|3"), b = c.path("Local|bot-1|4")
        #expect(a.hasPrefix(dir + "/") && a.hasSuffix(".png") && a != b)
        #expect(AvatarCache.fileName("Local|bot-1|3").count == 20)
        let p = try #require(c.file(key: "Local|bot-1|3", png: DEMO_AVATAR_PNG))
        #expect(p == a && FileManager.default.contents(atPath: p) == DEMO_AVATAR_PNG)
        let mode = try FileManager.default.attributesOfItem(atPath: p)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        // Written once: the same key gives the same file.
        #expect(c.file(key: "Local|bot-1|3", png: Data([1])) == p && FileManager.default.contents(atPath: p) == DEMO_AVATAR_PNG)
    }

    @Test func stringsFilesAndTheLocale() throws {
        let t = StringsFile.parse("/* generated */\n\"%d need you\" = \"%d precisam de você\";\n\"a \\\"q\\\"\" = \"b\\nc\";\n")
        #expect(t["%d need you"] == "%d precisam de você" && t["a \"q\""] == "b\nc")
        #expect(StringsFile.language(env: ["LANG": "pt_BR.UTF-8"]) == "pt-BR")
        #expect(StringsFile.language(env: ["LC_ALL": "en_US.UTF-8", "LANG": "pt_BR.UTF-8"]) == "en")
        #expect(StringsFile.language(env: [:], system: []) == "en")
        #expect(StringsFile.language(env: [:], system: ["pt-BR", "en"]) == "pt-BR", "launchd sets no LANG")
        // The repo's own strings: every pt-BR key is an English key.
        let dir = try #require(StringsFile.directory(env: [:], executable: #filePath))
        let pt = StringsFile.table(language: "pt-BR", directory: dir)
        #expect(pt["Needs you"] == "Precisa de você")
        #expect(pt["%@ (this computer)"] != nil)
        #expect(StringsFile.table(language: "en", directory: dir).isEmpty)
    }
}

@Suite struct SettingsFileTests {
    @Test func roundTripThroughTheFile() throws {
        let path = tempDir() + "/agent-board/settings.json"
        let s = FilePrefsStorage(path: path)
        var p = BoardPrefs.load(s)
        let old = p
        p.zoom = 125
        p.filters.needsMe = true
        p.hidden = [.agent]
        p.pairLogins = ["env-1": "dev@build"]
        p.profiles = [BoardProfile(id: "p1", name: "Work", members: ["github.com/acme/shop", "bot:Researcher"])]
        p.activeProfile = "p1"
        p.minWidth = 400
        p.save(changedFrom: old, to: s)
        let back = BoardPrefs.load(FilePrefsStorage(path: path))
        #expect(back == p)
        // Plain JSON on disk, private to the user, no temporary file left behind.
        let bytes = try #require(FileManager.default.contents(atPath: path))
        let raw = try #require(WireValue.parse(bytes))
        #expect(raw["zoom"] == .int(125) && raw["filters"]?["needsMe"] == .bool(true))
        #expect(raw["profiles"]?.array?.first?["name"] == .string("Work"))
        let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        let left = try FileManager.default.contentsOfDirectory(atPath: (path as NSString).deletingLastPathComponent)
        #expect(left == ["settings.json"])
    }

    @Test func aBrokenFileGivesTheDefaults() throws {
        let dir = tempDir()
        let path = dir + "/settings.json"
        try "{not json".write(toFile: path, atomically: true, encoding: .utf8)
        #expect(BoardPrefs.load(FilePrefsStorage(path: path)) == BoardPrefs())
    }

    @Test func typesStayExact() {
        let s = FilePrefsStorage(path: tempDir() + "/s.json")
        s.set("b", .bool(true)); s.set("i", .int(3)); s.set("d", .double(2.5)); s.set("x", .strings(["a"])); s.set("m", .map(["k": "v"]))
        #expect(s.bool("b") == true && s.int("b") == nil)
        #expect(s.int("i") == 3 && s.double("i") == 3 && s.bool("i") == nil)
        #expect(s.double("d") == 2.5 && s.int("d") == nil)
        #expect(s.strings("x") == ["a"] && s.map("m") == ["k": "v"])
        s.set("b", nil)
        #expect(s.bool("b") == nil)
    }
}
