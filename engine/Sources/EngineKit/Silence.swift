import AgentBoardCore
import Foundation

// `--serve`: notifications silenced on this computer, for every phone it notifies (docs/phone.md, "Silencing"): for a
// while, and in periods that repeat. `PushCenter` holds back what it would send while `end(at:)` says so, and sends the
// summary when that is over. Kept in `silence.json`, set by the phones' `silence.*` intents.

/// Silence that repeats: from an hour to an hour of `zone`, starting on `days`. `to` at or before `from` is the next day.
struct SilencePeriod: Codable, Equatable, Sendable {
    var id: String
    /// Minutes of the day.
    var from: Int
    var to: Int
    /// The days it starts on, 0 is Sunday.
    var days: [Int]
    var on = true
    /// The time zone of the phone that saved it.
    var zone: String
    /// Turned off by hand: silence of this period that ends by then does not hold.
    var skip: Int64?

    /// When it ends (ms), if it holds at `t`. The hours are the zone's own on that day, so they stay right across a
    /// daylight-saving change.
    func end(at t: Int64) -> Int64? {
        guard on, let tz = TimeZone(identifier: zone) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let now = Date(timeIntervalSince1970: Double(t) / 1000)
        func ends(startedDaysAgo n: Int) -> Int64? {
            guard let that = cal.date(byAdding: .day, value: -n, to: now) else { return nil }
            let d = cal.dateComponents([.year, .month, .day, .weekday], from: that)
            guard let day = d.day, let weekday = d.weekday, days.contains(weekday - 1) else { return nil }
            func ms(_ day: Int, _ minutes: Int) -> Int64? {
                cal.date(from: DateComponents(year: d.year, month: d.month, day: day, hour: minutes / 60, minute: minutes % 60))
                    .map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
            }
            guard let start = ms(day, from), let end = ms(to > from ? day : day + 1, to), start <= t, t < end, end > skip ?? 0 else { return nil }
            return end
        }
        return [0, 1].compactMap(ends).max()
    }
}

@MainActor
public final class Silence {
    struct State: Codable, Equatable {
        /// Silenced for a while: until this time (ms).
        var until: Int64?
        var periods: [SilencePeriod] = []
        /// Whether the phones are being held back now: its end is still to be told, also after a restart.
        var held = false
    }
    static let maxPeriods = 20, dayMs: Int64 = 24 * 3_600_000

    private(set) var state: State { didSet { if state != oldValue { save() } } }
    private let file: String?
    private var onDisk: Data?
    var clock: () -> Int64 = { Engine.clock }

    /// `file` nil: memory only (the demo).
    public init(file: String?) {
        self.file = file
        state = State()
        reload()
    }

    /// Takes what `--silence` wrote to the file since it was last read or saved here.
    func reload() {
        guard let file, let d = FileManager.default.contents(atPath: file), d != onDisk, let s = try? JSONDecoder().decode(State.self, from: d) else { return }
        onDisk = d
        state = s
    }

    private func save() {
        guard let file, let d = try? Wire.encoder.encode(state), d != onDisk else { return }
        onDisk = d
        PushSubscriberFile.write(d, to: file)
    }

    /// When the silence that holds now ends (ms), nil when nothing is silenced. What holds when one part ends carries it
    /// on; `Int64.max` when that goes on past a week.
    public var end: Int64? {
        let now = clock()
        var t = now
        while t - now < 8 * Self.dayMs {
            guard let next = ([state.until ?? 0] + state.periods.compactMap { $0.end(at: t) }).max(), next > t else { return t > now ? t : nil }
            t = next
        }
        return .max
    }

    func setHeld(_ on: Bool) { state.held = on }

    func start(until: Int64) -> Bool {
        let now = clock()
        guard until > now, until <= now + 2 * Self.dayMs else { return false }
        state.until = until
        return true
    }

    /// His tap: the silence that holds now is over. The periods hold again the next time they start.
    func stop() {
        let now = clock()
        var s = state
        s.until = nil
        for i in s.periods.indices { if let e = s.periods[i].end(at: now) { s.periods[i].skip = e } }
        state = s
    }

    func add(from: Int, to: Int, days: [Int], zone: String) -> Bool {
        guard (0..<1440).contains(from), (0..<1440).contains(to), !days.isEmpty, days.allSatisfy((0...6).contains),
              zone.count <= 64, TimeZone(identifier: zone) != nil, state.periods.count < Self.maxPeriods else { return false }
        state.periods.append(SilencePeriod(id: AndroidCenter.random(6), from: from, to: to, days: Set(days).sorted(), zone: zone))
        return true
    }

    func set(_ id: String, on: Bool) -> Bool {
        guard let i = state.periods.firstIndex(where: { $0.id == id }) else { return false }
        var p = state.periods[i]
        p.on = on
        p.skip = nil
        state.periods[i] = p
        return true
    }

    func delete(_ id: String) { state.periods.removeAll { $0.id == id } }

    /// What the phones get: `end` null when nothing is silenced, 0 when it has no end in sight.
    var wire: WireValue {
        .object(["type": .string("silence"), "end": end.map { .int($0 == .max ? 0 : $0) } ?? .null, "periods": .array(state.periods.map { p in
            .object(["id": .string(p.id), "from": .int(Int64(p.from)), "to": .int(Int64(p.to)), "days": .array(p.days.map { .int(Int64($0)) }),
                     "on": .bool(p.on), "zone": .string(p.zone)])
        })])
    }
}

extension Silence {
    /// `--silence <HH:MM>|off`, from a shell on this computer: until the next time its clock says so, or over now. What it
    /// did, or nil for another argument. The running service reads the file within a second.
    public func command(_ arg: String) -> String? {
        if arg == "off" { stop(); return "notifications are back on" }
        let p = arg.split(separator: ":", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard arg.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil, p[0] < 24, p[1] < 60,
              let at = Calendar.current.nextDate(after: Date(timeIntervalSince1970: Double(clock()) / 1000), matching: DateComponents(hour: p[0], minute: p[1]), matchingPolicy: .nextTime),
              start(until: Int64(at.timeIntervalSince1970 * 1000)) else { return nil }
        return "notifications are silenced until \(arg)"
    }
}

extension Server {
    /// `silence.start {minutes}` or `{until}` (ms), `silence.stop`, `silence.addPeriod {from, to, days, zone}` (minutes of the
    /// day; 0 is Sunday), `silence.setPeriod {period, on}`, `silence.deletePeriod {period}`; what is wrong with it, or nil.
    func silenceIntent(_ push: PushCenter, _ type: String, _ m: WireValue) -> String? {
        let s = push.silence
        s.reload()
        var error: String?
        switch type {
        case "silence.start":
            let until = m["minutes"]?.int.flatMap { (1...1440).contains($0) ? s.clock() + Int64($0) * 60_000 : nil } ?? m["until"]?.int.map(Int64.init)
            if !(until.map(s.start) ?? false) { error = L("Choose the hour it ends.") }
        case "silence.stop": s.stop()
        case "silence.addPeriod":
            if !s.add(from: m["from"]?.int ?? -1, to: m["to"]?.int ?? -1, days: m["days"]?.array?.compactMap(\.int) ?? [], zone: m["zone"]?.string ?? "") {
                error = L("Choose its hours and at least one day.")
            }
        case "silence.setPeriod": if !s.set(m["period"]?.string ?? "", on: m["on"]?.bool ?? true) { error = L("This period is gone.") }
        case "silence.deletePeriod": s.delete(m["period"]?.string ?? "")
        default: error = "Not available here."
        }
        push.checkSilence()
        return error
    }

    func pushSilence(_ c: Client) {
        guard let now = push?.silence.wire, c.silence != now else { return }
        c.silence = now
        send(c, Wire.line(now))
    }
}
