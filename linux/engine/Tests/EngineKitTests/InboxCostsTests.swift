import Foundation
import Testing
@testable import EngineKit

/// The AI analysis's costs: a record per call, the price table, the totals and the monthly limit.
extension InboxTests {
    static let jevUse = InboxUsage(provider: "typesafe", model: "jev-1.14.0", input: 1_000_000, output: 40)
    static let haikuUse = InboxUsage(provider: "anthropic", model: "claude-haiku-5-5", input: 2000, output: 100, cacheRead: 1000, cacheWrite: 800)

    @Test func eachCallIsRecordedWithItsCostAndNoText() async throws {
        _ = testSetup
        let dir = NSTemporaryDirectory() + "inbox-costs-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let inbox = Inbox(store: InboxStore(dir: dir))
        inbox.classifier = FakeJudge(answer: InboxJudgment(state: .question, goAhead: 0.9, usage: Self.jevUse))
        let writer = FakeWriter(InboxBrief(about: "Secret about", status: "Secret status", ask: "Secret ask"))
        writer.usage = Self.haikuUse
        inbox.writer = writer
        inbox.clock = { NOW + 10 * Self.m }
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: Self.long)]), now: NOW + Self.m)
        await settle(inbox)
        let r = inbox.costs.records
        #expect(r.count == 2 && r.allSatisfy { $0.ok && $0.project == "Shop" } && r[0].run == r[1].run)
        // Jev: input billed at $0.042 per million, output free. Haiku: input, output, cache reads and writes.
        #expect(r.first { $0.provider == "typesafe" }?.usd == 0.042)
        let haiku = try #require(r.first { $0.provider == "anthropic" })
        #expect(abs(haiku.usd! - (2000 * 0.10 + 100 * 0.50 + 1000 * 0.01 + 800 * 0.125) / 1_000_000) < 1e-12)
        #expect(haiku.cacheRead == 1000 && haiku.cacheWrite == 800 && haiku.model == "claude-haiku-5-5")
        // On disk: one 0600 JSON line per call in the month's file, in a 0700 folder; never the message or the answer.
        let file = "\(dir)/costs/\(InboxCosts.month(NOW + 10 * Self.m)).jsonl"
        let text = try String(contentsOfFile: file, encoding: .utf8)
        #expect(text.split(separator: "\n").count == 2)
        for secret in ["cart totals", "Secret", "round per line"] { #expect(!text.contains(secret)) }
        #expect((try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int) == 0o600)
        #expect((try FileManager.default.attributesOfItem(atPath: "\(dir)/costs")[.posixPermissions] as? Int) == 0o700)
        // Read back by a new engine.
        #expect(InboxCosts(dir: "\(dir)/costs", now: NOW + 10 * Self.m).records == r)
    }

    @Test func aFailedAnswerWithUsageIsRecordedAndAnUnknownModelHasNoCost() throws {
        // Jev answered in a shape the engine can't read: billed all the same, recorded as failed.
        let bad = #"{"model":"jev-1.14.0","answers":{},"usage":{"input_tokens":300,"output_tokens":2}}"#
        do { _ = try InboxAIError.withUsage(Data(bad.utf8), provider: "typesafe", model: JevClassifier.model, JevClassifier.parse) { $0.usage = $1 }; Issue.record("parsed") }
        catch let e as InboxAIError { #expect(e.usage == InboxUsage(provider: "typesafe", model: "jev-1.14.0", input: 300, output: 2)) }
        // A model missing from the price table: its tokens, cost unknown (never guessed).
        let r = InboxCostRecord(at: NOW, usage: InboxUsage(provider: "typesafe", model: "jev-2.0.0", input: 500, output: 3), project: "P", ok: true, run: "a")
        #expect(r.usd == nil && r.input == 500)
        let costs = InboxCosts(dir: nil, now: NOW, records: [r])
        #expect(costs.total(from: 0) == InboxCosts.Total(usd: 0, unknown: 1, calls: 1))
    }

    @Test func totalsPerDayModelAndProject() async {
        let day: Int64 = 86_400_000
        let rec = { (at: Int64, u: InboxUsage, project: String, ok: Bool, run: String) in InboxCostRecord(at: at, usage: u, project: project, ok: ok, run: run) }
        let jev = InboxUsage(provider: "typesafe", model: "jev-1.14.0", input: 100_000, output: 5) // $0.0042
        let haiku = InboxUsage(provider: "anthropic", model: "claude-haiku-5-5", input: 10_000, output: 2000) // $0.002
        let lastMonth = InboxCosts.monthStart(NOW, back: 1) + day
        let costs = InboxCosts(dir: nil, now: NOW, records: [
            rec(lastMonth, jev, "Old", true, "0"),
            rec(NOW - 8 * day, jev, "Shop", true, "1"),
            rec(NOW - day, jev, "Shop", true, "2"), rec(NOW - day, haiku, "Shop", false, "2"),
            rec(NOW, jev, "Blog", true, "3"),
        ])
        let s = costs.summary(period: "7d", now: NOW)
        #expect(abs(s.today.usd - 0.0042) < 1e-12 && s.today.calls == 1)
        #expect(s.week.calls == 3 && abs(s.week.usd - 0.0104) < 1e-12)
        #expect(s.days.count == 30 && s.days.last?.day == Inbox.day(NOW))
        #expect(abs((s.days[28].usd["anthropic"] ?? 0) - 0.002) < 1e-12 && abs((s.days[28].usd["typesafe"] ?? 0) - 0.0042) < 1e-12)
        // The period: by model and by project (most first), failed calls, analyses and the average per analysis.
        #expect(s.period.total.calls == 3 && s.period.failed == 1 && s.period.analyses == 2)
        #expect(abs(s.period.avg! - 0.0104 / 2) < 1e-12)
        #expect(s.period.byModel.map(\.name) == ["jev-1.14.0", "claude-haiku-5-5"] && s.period.byModel[0].calls == 2 && s.period.byModel[0].input == 200_000)
        #expect(s.period.byProject.map(\.name) == ["Shop", "Blog"])
        let last = costs.summary(period: "lastMonth", now: NOW)
        #expect(last.lastMonth.calls == last.period.total.calls && last.period.byProject.contains { $0.name == "Old" })
    }

    @Test func theMonthlyLimitTurnsAIOff() async {
        _ = testSetup
        let judge = FakeJudge(answer: InboxJudgment(state: .question, goAhead: 0.9, usage: Self.jevUse)) // $0.042 each
        let inbox = aiInbox(judge, nil)
        inbox.setLimit(0.05)
        inbox.observe(snap([agent(.done, at: NOW, last: "Done.")]), now: NOW)
        inbox.observe(snap([agent(.done, at: NOW + Self.m, last: "One")]), now: NOW + Self.m)
        await settle(inbox)
        #expect(inbox.aiSetting && !inbox.offByLimit)
        inbox.observe(snap([agent(.done, at: NOW + 2 * Self.m, last: "Two")]), now: NOW + 2 * Self.m)
        await settle(inbox)
        // Reached: off by itself, and nothing more is sent.
        #expect(!inbox.aiSetting && inbox.offByLimit && judge.calls.count == 2)
        inbox.observe(snap([agent(.done, at: NOW + 3 * Self.m, last: "Three")]), now: NOW + 3 * Self.m)
        await settle(inbox)
        #expect(judge.calls.count == 2)
        // Turned back on by hand: it stays on past the limit this month.
        inbox.setAI(true)
        inbox.observe(snap([agent(.done, at: NOW + 4 * Self.m, last: "Four")]), now: NOW + 4 * Self.m)
        await settle(inbox)
        #expect(inbox.aiSetting && judge.calls.count == 3)
        // A new limit ends that: still reached, off again; a higher one lifts it.
        inbox.setLimit(0.1)
        #expect(!inbox.aiSetting && inbox.offByLimit)
        inbox.setLimit(1)
        #expect(inbox.aiSetting && !inbox.offByLimit)
        // A new month turns it back on after the limit turned it off.
        inbox.setLimit(0.1)
        #expect(inbox.offByLimit)
        inbox.clock = { InboxCosts.monthStart(NOW, back: -1) + 3_600_000 }
        inbox.observe(snap([agent(.done, at: NOW + 4 * Self.m, last: "Four")]), now: NOW + 5 * Self.m)
        #expect(inbox.aiSetting && !inbox.offByLimit)
    }

    @Test func demoCostsFillTheMonth() {
        let s = InboxCosts(dir: nil, now: NOW, records: InboxCosts.demo(now: NOW)).summary(period: "month", now: NOW)
        #expect(s.days.filter { ($0.usd["typesafe"] ?? 0) > 0 }.count == 30 && s.period.byModel.count >= 2 && s.lastMonth.unknown > 0)
    }
}
