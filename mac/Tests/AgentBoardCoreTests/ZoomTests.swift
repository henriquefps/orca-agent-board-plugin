import Testing
@testable import AgentBoardCore

@Suite struct ZoomTests {
    @Test func stepsUpAndDownLikeABrowser() {
        var p = 100, ups: [Int] = []
        for _ in 0..<6 { p = Zoom.zoomIn(p); ups.append(p) }
        #expect(ups == [110, 125, 150, 175, 175, 175])
        var downs: [Int] = []
        for _ in 0..<8 { p = Zoom.zoomOut(p); downs.append(p) }
        #expect(downs == [150, 125, 110, 100, 90, 80, 80, 80])
    }

    @Test func clampsToTheNearestStep() {
        #expect(Zoom.clamp(100) == 100)
        #expect(Zoom.clamp(10) == 80)
        #expect(Zoom.clamp(500) == 175)
        #expect(Zoom.clamp(130) == 125)
        #expect(Zoom.clamp(140) == 150)
        #expect(Zoom.clamp(0) == 80)
    }

    @Test func offStepValuesMoveToTheNextStep() {
        #expect(Zoom.zoomIn(105) == 110)
        #expect(Zoom.zoomOut(105) == 100)
        #expect(Zoom.zoomIn(500) == 175)
        #expect(Zoom.zoomOut(10) == 80)
    }

    @Test func actions() {
        #expect(Zoom.apply(.zoomIn, to: 100) == 110)
        #expect(Zoom.apply(.zoomOut, to: 100) == 90)
        #expect(Zoom.apply(.actualSize, to: 175) == 100)
    }

    @Test func fontSizesNeverGoUnderTwelve() {
        for p in Zoom.steps { for base in stride(from: 10.0, through: 24, by: 1) {
            let s = Zoom.fontSize(base, scale: Zoom.scale(p))
            #expect(s >= 12, "\(base) pt at \(p)% = \(s)")
            if base * Zoom.scale(p) >= 12 { #expect(s == base * Zoom.scale(p)) }
        } }
        #expect(Zoom.fontSize(13, scale: 0.8) == 12)
        #expect(Zoom.fontSize(16, scale: 0.8) == 12.8)
        #expect(Zoom.fontSize(14, scale: 1.5) == 21)
    }

    @Test func keys() {
        #expect(Zoom.action(characters: "+", command: true) == .zoomIn)
        #expect(Zoom.action(characters: "=", command: true) == .zoomIn)
        #expect(Zoom.action(characters: "-", command: true) == .zoomOut)
        #expect(Zoom.action(characters: "0", command: true) == .actualSize)
        #expect(Zoom.action(characters: "=", command: false) == nil)
        #expect(Zoom.action(characters: "=", command: true, option: true) == nil)
        #expect(Zoom.action(characters: "r", command: true) == nil)
    }
}
