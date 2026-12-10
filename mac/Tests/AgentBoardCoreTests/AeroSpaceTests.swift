import Testing
@testable import AgentBoardCore

@Suite struct AeroSpaceTests {
    @Test func parsesWindowList() {
        let ws = AeroSpace.parseWindows("130638|dev.hfps.agent-board|h_tiles\n129956|com.stablyai.orca|floating\nbad line\n")
        #expect(ws.count == 2)
        #expect(ws[0] == .init(id: 130638, bundleID: "dev.hfps.agent-board", layout: "h_tiles"))
        #expect(!ws[0].isFloating)
        #expect(ws[1].isFloating)
    }
    @Test func clamp() {
        #expect(AeroSpace.clampWidth(900, min: 380, max: 520) == 520)
        #expect(AeroSpace.clampWidth(100, min: 380, max: 520) == 380)
        #expect(AeroSpace.clampWidth(450, min: 380, max: 520) == 450)
        #expect(AeroSpace.targetWidth(current: 1000, min: 380, max: 520.4) == 520)
    }
    @Test func resolveOverrideMissingBinary() {
        #expect(AeroSpace.resolve(override: "/nonexistent/aerospace") == nil)
    }
}
