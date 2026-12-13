import Foundation
import Testing
@testable import AgentBoardCore

/// The settings model (moved from the Mac app's Prefs in 0.10.5): defaults, the stored keys and codecs, the rules.
@Suite struct BoardPrefsTests {
    @Test func emptyStorageGivesTheDefaults() {
        let p = BoardPrefs.load(MemoryPrefsStorage())
        #expect(p == BoardPrefs())
        #expect(p.defaultView == .list && p.floatingChats && p.bringOrcaToFront && p.switcherEnabled)
        #expect(!p.showBotsBoard && !p.notifyNeedsYou && !p.elementsOpen)
        #expect(p.minWidth == 380 && p.maxWidth == 520 && p.zoom == Zoom.actualSize)
        #expect(p.filters == Filters() && p.filters.hideChildren && p.filters.hideIdle)
        #expect(p.profiles.isEmpty && p.activeProfile.isEmpty && p.profileScope == nil)
    }

    @Test func savedValuesRoundTrip() {
        let s = MemoryPrefsStorage()
        var p = BoardPrefs.load(s)
        let old = p
        p.defaultView = .projects
        p.floatingChats = false
        p.filters.needsMe = true; p.filters.recentDays = 3
        p.hidden = [.time, .agent]
        p.closedGroups = ["b", "a"]
        p.zoom = 125
        p.pairLogins = ["env-1": "me@box"]
        p.profiles = [BoardProfile(id: "p1", name: "Work", members: ["k"])]
        p.activeProfile = "p1"
        p.rememberOpen("agent:x")
        p.save(changedFrom: old, to: s)
        #expect(s.strings(PrefKey.hidden) == ["agent", "time"])
        #expect(s.strings(PrefKey.closedGroups) == ["a", "b"])
        #expect(s.string(PrefKey.defaultView) == "projects")
        let back = BoardPrefs.load(s)
        #expect(back == p)
        #expect(back.profileScope == ["k"] && back.activeProfileName == "Work")
    }

    @Test func onlyChangedKeysAreWritten() {
        let s = MemoryPrefsStorage()
        var p = BoardPrefs.load(s)
        let old = p
        p.host = "CachyOS"
        p.save(changedFrom: old, to: s)
        #expect(Array(s.values.keys) == [PrefKey.host])
    }

    @Test func widthLimitsKeepTheirOrder() {
        var p = BoardPrefs()
        p.minWidth = 700
        #expect(p.maxWidth == 700)
        p.maxWidth = 400
        #expect(p.minWidth == 400)
        let s = MemoryPrefsStorage([PrefKey.minWidth: .double(900), PrefKey.maxWidth: .double(500)])
        let q = BoardPrefs.load(s)
        #expect(q.minWidth == 500 && q.maxWidth == 900)
    }

    @Test func deletingTheActiveProfilePicksAll() {
        var p = BoardPrefs()
        p.profiles = [BoardProfile(id: "p1", name: "A"), BoardProfile(id: "p2", name: "B")]
        p.activeProfile = "p2"
        p.profiles.removeLast()
        #expect(p.activeProfile == "")
        // An unknown saved id loads as All.
        let s = MemoryPrefsStorage([PrefKey.activeProfile: .string("gone")])
        #expect(BoardPrefs.load(s).activeProfile == "")
    }

    @Test func goneKeysAreRemovedAndBadDataFallsBack() {
        let s = MemoryPrefsStorage(["refreshSeconds": .int(30), "suggestedReplies": .bool(true),
                                    PrefKey.filters: .data(Data("nope".utf8)), PrefKey.zoom: .int(9999),
                                    PrefKey.defaultView: .string("kanban"), PrefKey.hidden: .strings(["time", "bogus"])])
        let p = BoardPrefs.load(s)
        #expect(s.values["refreshSeconds"] == nil && s.values["suggestedReplies"] == nil)
        #expect(p.filters == Filters() && p.zoom == Zoom.clamp(9999) && p.defaultView == .list && p.hidden == [.time])
    }

    @Test func demoProfilesOnlyWhenNoneWereSaved() {
        let demo = [BoardProfile(id: "d", name: "Demo")]
        #expect(BoardPrefs.load(MemoryPrefsStorage(), demoProfiles: demo).profiles == demo)
        let saved = try! JSONEncoder().encode([BoardProfile]())
        #expect(BoardPrefs.load(MemoryPrefsStorage([PrefKey.profiles: .data(saved)]), demoProfiles: demo).profiles.isEmpty)
    }

    @Test func groupsZoomAndQuery() {
        var p = BoardPrefs()
        p.setGroup("g", open: false)
        #expect(p.closedGroups == ["g"])
        p.setGroup("g", open: true)
        #expect(p.closedGroups.isEmpty)
        p.zoom(.zoomIn)
        #expect(p.zoom > Zoom.actualSize)
        p.host = "Local"
        let q = p.query(view: .tree, search: "x", now: 5)
        #expect(q == BoardQuery(view: .tree, host: "Local", q: "x", filters: p.filters, now: 5, profile: nil))
        #expect(AppearanceChoice(rawValue: "dark")?.title == "Dark")
    }
}
