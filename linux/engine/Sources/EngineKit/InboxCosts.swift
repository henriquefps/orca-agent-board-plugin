import Foundation

// What the Inbox's AI analysis (Jev, the briefs and the plan) and the tasks' ledger (Tasks.swift) spend (docs/inbox.md, "Costs"). One record per call the API answered with usage
// (successful or not): when, which provider and model, the tokens, the cost in USD (nil when the model is not in the
// price table: shown as unknown, never guessed), the row's project and whether it worked. Never any text. Kept in
// `~/.config/agent-board/inbox/costs/` (0700), one 0600 JSON-lines file per month (`2026-12.jsonl`), appended, 13 months.

/// One call's tokens as the API reported them.
public struct InboxUsage: Sendable, Equatable {
    /// `typesafe` or `anthropic`.
    public var provider: String
    public var model: String
    public var input: Int
    public var output: Int
    public var cacheRead = 0
    public var cacheWrite = 0
    public init(provider: String, model: String, input: Int, output: Int, cacheRead: Int = 0, cacheWrite: Int = 0) {
        self.provider = provider; self.model = model; self.input = input; self.output = output
        self.cacheRead = cacheRead; self.cacheWrite = cacheWrite
    }

    /// Jev's `usage {input_tokens, output_tokens}` and the Messages API's (with cache reads and writes), or nil.
    static func parse(_ d: Data, provider: String, model: String) -> InboxUsage? {
        let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        guard let u = o?["usage"] as? [String: Any] else { return nil }
        let n = { (k: String) in (u[k] as? NSNumber)?.intValue ?? 0 }
        return InboxUsage(provider: provider, model: o?["model"] as? String ?? model, input: n("input_tokens"), output: n("output_tokens"),
                          cacheRead: n("cache_read_input_tokens"), cacheWrite: n("cache_creation_input_tokens"))
    }
}

/// USD per million tokens, by model. Checked 2026-12-16:
/// - `jev-1.14.0`: https://docs.typesafe.ai/models ($0.042 input, output free).
/// - `claude-haiku-5-5`: https://platform.claude.com/docs/en/about-claude/pricing ($0.10 input, $0.50 output for
///   prompts up to 100K tokens, which the inbox's never reach; cache reads 0.1x input, 5-minute cache writes 1.25x).
/// - `claude-sonnet-5-5`, checked 2026-12-19: https://platform.claude.com/docs/en/about-claude/pricing ($2 input, $10
///   output, $0.10 cache reads, $2.50 5-minute cache writes; one price for every prompt size).
/// - `claude-sonnet-5-6`, checked 2026-12-24: the same page, the same prices as Sonnet 5.5.
/// A model missing here records its tokens with the cost unknown.
public enum InboxPrices {
    static let table: [String: (input: Double, output: Double, cacheRead: Double, cacheWrite: Double)] = [
        "jev-1.14.0": (0.042, 0, 0, 0),
        "claude-haiku-5-5": (0.10, 0.50, 0.01, 0.125),
        "claude-sonnet-5-5": (2, 10, 0.10, 2.50),
        "claude-sonnet-5-6": (2, 10, 0.10, 2.50),
    ]

    public static func usd(_ u: InboxUsage) -> Double? {
        guard let p = table[u.model] else { return nil }
        return (Double(u.input) * p.input + Double(u.output) * p.output + Double(u.cacheRead) * p.cacheRead + Double(u.cacheWrite) * p.cacheWrite) / 1_000_000
    }
}

public struct InboxCostRecord: Codable, Equatable, Sendable {
    /// When (ms).
    public var at: Int64
    public var provider: String
    public var model: String
    public var input: Int
    public var output: Int
    public var cacheRead: Int?
    public var cacheWrite: Int?
    /// nil: the model is not in `InboxPrices`.
    public var usd: Double?
    public var project: String
    public var ok: Bool
    /// Shared by the calls of one analysis (the average per analysis counts them).
    public var run: String
    /// `tasks` (Tasks.swift); nil: the Inbox.
    public var feature: String?

    public init(at: Int64, usage u: InboxUsage, project: String, ok: Bool, run: String, feature: String? = nil) {
        self.feature = feature
        self.at = at; provider = u.provider; model = u.model; input = u.input; output = u.output
        cacheRead = u.cacheRead > 0 ? u.cacheRead : nil; cacheWrite = u.cacheWrite > 0 ? u.cacheWrite : nil
        usd = InboxPrices.usd(u); self.project = project; self.ok = ok; self.run = run
    }
}

/// The records of this month and the last (all the totals need), and the monthly files on disk.
@MainActor
public final class InboxCosts {
    static let keepMonths = 13
    /// Nil keeps them in memory only (tests, demo data).
    let dir: String?
    public private(set) var records: [InboxCostRecord]

    public init(dir: String?, now: Int64, records: [InboxCostRecord] = []) {
        self.dir = dir
        self.records = records
        if let dir {
            for m in [Self.month(Self.monthStart(now, back: 1)), Self.month(now)] {
                guard let d = FileManager.default.contents(atPath: "\(dir)/\(m).jsonl") else { continue }
                for line in d.split(separator: UInt8(ascii: "\n")) {
                    if let r = try? JSONDecoder().decode(InboxCostRecord.self, from: Data(line)) { self.records.append(r) }
                }
            }
            prune(now)
        }
    }

    public func add(_ r: InboxCostRecord) {
        records.append(r)
        let from = Self.monthStart(r.at, back: 1)
        if records.first.map({ $0.at < from }) == true { records.removeAll { $0.at < from } }
        guard let dir, var line = try? JSONEncoder().encode(r) else { return }
        line.append(UInt8(ascii: "\n"))
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir, 0o700)
        let path = "\(dir)/\(Self.month(r.at)).jsonl"
        let isNew = !FileManager.default.fileExists(atPath: path)
        let fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard fd >= 0 else { return }
        _ = line.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        close(fd)
        if isNew { prune(r.at) }
    }

    /// Drops the monthly files older than 13 months.
    func prune(_ now: Int64) {
        guard let dir else { return }
        let oldest = Self.month(Self.monthStart(now, back: Self.keepMonths - 1))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".jsonl") && name < "\(oldest).jsonl" {
            unlink("\(dir)/\(name)")
        }
    }

    // MARK: Totals

    public struct Total: Encodable, Equatable {
        public var usd = 0.0
        /// Calls whose cost is unknown (their model is not in the price table).
        public var unknown = 0
        public var calls = 0
    }

    public struct Group: Encodable, Equatable {
        public var name: String
        public var usd = 0.0
        public var unknown = 0
        public var calls = 0
        public var input = 0
        public var output = 0
    }

    public struct Day: Encodable, Equatable {
        /// `yyyy-MM-dd`, local time.
        public var day: String
        /// USD by provider (`typesafe`, `anthropic`).
        public var usd: [String: Double]
    }

    /// One period's split (`7d`, `month`, `lastMonth`).
    public struct Period: Encodable, Equatable {
        public var period: String
        public var total = Total()
        public var failed = 0
        public var analyses = 0
        /// Known cost per analysis; nil without analyses.
        public var avg: Double?
        public var byModel: [Group] = []
        public var byProject: [Group] = []
        /// `inbox` and `tasks`.
        public var byFeature: [Group] = []
    }

    public struct Summary: Encodable, Equatable {
        public var today: Total
        public var week: Total
        public var month: Total
        public var lastMonth: Total
        /// The last 30 days, oldest first.
        public var days: [Day]
        public var period: Period
    }

    /// `feature` (`inbox` or `tasks`): its calls alone.
    public func total(from: Int64, to: Int64 = .max, feature: String? = nil) -> Total {
        var t = Total()
        for r in records where r.at >= from && r.at < to && (feature == nil || (r.feature ?? "inbox") == feature) {
            t.calls += 1
            if let u = r.usd { t.usd += u } else { t.unknown += 1 }
        }
        return t
    }

    /// The costs page: totals for today, 7 days, this month and last month; the last 30 days by provider; `period`'s
    /// split by model and project, its calls, failed calls and average per analysis.
    public func summary(period: String, now: Int64) -> Summary {
        let today = Self.dayStart(now, back: 0), month = Self.monthStart(now, back: 0), last = Self.monthStart(now, back: 1)
        var days: [Day] = []
        for i in (0..<30).reversed() {
            let from = Self.dayStart(now, back: i), to = Self.dayStart(now, back: i - 1)
            var usd: [String: Double] = ["typesafe": 0, "anthropic": 0]
            for r in records where r.at >= from && r.at < to { usd[r.provider, default: 0] += r.usd ?? 0 }
            days.append(Day(day: Inbox.day(from), usd: usd))
        }
        let (from, to): (Int64, Int64) = switch period {
        case "7d": (Self.dayStart(now, back: 6), .max)
        case "lastMonth": (last, month)
        default: (month, .max)
        }
        var p = Period(period: ["7d", "lastMonth"].contains(period) ? period : "month")
        var models: [String: Group] = [:], projects: [String: Group] = [:], features: [String: Group] = [:], runs: Set<String> = []
        for r in records where r.at >= from && r.at < to {
            p.total.calls += 1
            if let u = r.usd { p.total.usd += u } else { p.total.unknown += 1 }
            if !r.ok { p.failed += 1 }
            runs.insert(r.run)
            func count(_ groups: inout [String: Group], _ name: String) {
                var g = groups[name] ?? Group(name: name)
                g.calls += 1; g.input += r.input; g.output += r.output
                if let u = r.usd { g.usd += u } else { g.unknown += 1 }
                groups[name] = g
            }
            count(&models, r.model); count(&projects, r.project.isEmpty ? "—" : r.project); count(&features, r.feature ?? "inbox")
        }
        p.analyses = runs.count
        p.avg = runs.isEmpty ? nil : p.total.usd / Double(runs.count)
        let order: (Group, Group) -> Bool = { $0.usd != $1.usd ? $0.usd > $1.usd : $0.name < $1.name }
        p.byModel = models.values.sorted(by: order)
        p.byProject = projects.values.sorted(by: order)
        p.byFeature = features.values.sorted(by: order)
        return Summary(today: total(from: today), week: total(from: Self.dayStart(now, back: 6)), month: total(from: month),
                       lastMonth: total(from: last, to: month), days: days, period: p)
    }

    // MARK: Local calendar

    static func dayStart(_ ms: Int64, back days: Int) -> Int64 {
        let c = Calendar.current
        let d = c.date(byAdding: .day, value: -days, to: c.startOfDay(for: Date(timeIntervalSince1970: Double(ms) / 1000)))!
        return Int64(d.timeIntervalSince1970 * 1000)
    }

    static func monthStart(_ ms: Int64, back months: Int) -> Int64 {
        let c = Calendar.current
        let start = c.date(from: c.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(ms) / 1000)))!
        return Int64(c.date(byAdding: .month, value: -months, to: start)!.timeIntervalSince1970 * 1000)
    }

    /// `yyyy-MM`, local time.
    static func month(_ ms: Int64) -> String { String(Inbox.day(ms).prefix(7)) }
}

// MARK: Demo data

extension InboxCosts {
    /// `--demo`: about 45 days of invented calls (Jev and a brief on every analysis, a few plans a day, the last week's
    /// plans on Sonnet, a few failed calls, three on an older Jev with no price), today's 14 analyses matching Settings'
    /// demo counts.
    static func demo(now: Int64) -> [InboxCostRecord] {
        var seed: UInt64 = 42
        func rnd(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        let projects = ["orca-agent-board", "checkout-web", "research", "payments-api"]
        var out: [InboxCostRecord] = []
        for back in (0..<45).reversed() {
            let start = dayStart(now, back: back)
            let n = back == 0 ? 14 : 4 + rnd(20)
            for i in 0..<n {
                let at = back == 0 ? now - Int64(n - i) * 9 * 60_000 : start + Int64(8 * 3_600_000 + rnd(12 * 3_600_000))
                let run = "d\(back)-\(i)", project = projects[rnd(projects.count) % (rnd(3) == 0 ? 2 : 4)]
                let old = back > 40 && i < 1 && back < 44
                out.append(InboxCostRecord(at: at, usage: InboxUsage(provider: "typesafe", model: old ? "jev-1.13.0" : "jev-1.14.0", input: 700 + rnd(2400), output: 18),
                                           project: project, ok: rnd(60) != 0, run: run))
                out.append(InboxCostRecord(at: at + 1200, usage: InboxUsage(provider: "anthropic", model: "claude-haiku-5-5", input: 1500 + rnd(6000), output: 150 + rnd(300)),
                                           project: project, ok: rnd(80) != 0, run: run))
                if i % 3 == 1 {
                    out.append(InboxCostRecord(at: at + 2000, usage: InboxUsage(provider: "anthropic", model: "claude-haiku-5-5", input: 2500 + rnd(4000), output: 200 + rnd(400)),
                                               project: project, ok: true, run: "k\(back)-\(i)", feature: "tasks"))
                }
                if i % 4 == 3 {
                    out.append(InboxCostRecord(at: at + 61_000, usage: InboxUsage(provider: "anthropic", model: back < 7 ? "claude-sonnet-5-5" : "claude-haiku-5-5",
                                                                                   input: 1500 + rnd(3000), output: 300 + rnd(500)),
                                               project: "", ok: true, run: "p\(back)-\(i)"))
                }
            }
        }
        return out.sorted { $0.at < $1.at }
    }
}
