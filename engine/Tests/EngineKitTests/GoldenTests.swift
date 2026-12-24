import AgentBoardCore
import Foundation
import Testing
@testable import EngineKit

/// The protocol's shapes on Core's demo board, against golden JSON files (`Golden/*.json`). `UPDATE_GOLDEN=1 swift
/// test` rewrites them; review the diff.
@Suite struct GoldenTests {
    static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden").path

    static func check<T: Encodable>(_ name: String, _ value: T) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let data = try e.encode(value)
        let path = "\(dir)/\(name).json"
        if ProcessInfo.processInfo.environment["UPDATE_GOLDEN"] == "1" {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try (String(decoding: data, as: UTF8.self) + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            return
        }
        let golden = try #require(FileManager.default.contents(atPath: path), "missing \(path): run UPDATE_GOLDEN=1 swift test")
        // Compared as JSON values, so formatting does not matter.
        let got = WireValue.parse(data), want = WireValue.parse(golden)
        #expect(got == want, "\(name) differs from \(path)")
        if got != want { try? data.write(to: URL(fileURLWithPath: NSTemporaryDirectory() + "\(name).actual.json")) }
    }

    @Test(arguments: ViewName.allCases) func board(_ view: ViewName) throws {
        try Self.check("board-\(view.rawValue)", ViewModels.board(demoInputs(view: view)))
    }

    @Test func pinnedBotsAndHiddenElements() throws {
        var i = demoInputs(view: .list)
        i.prefs.showBotsBoard = true
        i.prefs.hidden = [.agent, .time]
        i.prefs.closedGroups = ["bot:Build server|Release Watcher"]
        try Self.check("board-list-pinned", ViewModels.board(i))
    }

    @Test func sections() throws {
        let i = demoInputs(view: .projects)
        try Self.check("header", ViewModels.header(i))
        try Self.check("machines", ViewModels.machines(i))
        try Self.check("profiles", ViewModels.profiles(i))
        try Self.check("settings", ViewModels.settings(i))
        try Self.check("tray", ViewModels.tray(i))
        try Self.check("switcher-empty", ViewModels.switcher(i, query: ""))
        try Self.check("switcher-query", ViewModels.switcher(i, query: "chk"))
    }

    @Test func emptyStates() throws {
        var i = demoInputs(view: .list)
        i.search = "nothing-has-this-text"
        let b = ViewModels.board(i)
        #expect(b.items.isEmpty && b.empty?.text == "Nothing matches these filters." && b.empty?.kind == "plain")
        i.prefs.activeProfile = i.prefs.profiles[0].id
        #expect(ViewModels.board(i).empty?.kind == "profile")
    }
}
