import AgentBoardCore
import Foundation

// `--demo --demo-task-service`: a task service in memory that speaks the part of the contract the engine uses (docs/tasks.md),
// with invented tasks on the demo board's chats. Nothing is called. The checks and the tests act on it as an agent, or make it
// stop answering.

@MainActor
final class DemoTaskService {
    struct Entry { var task: Int; var at: Int64; var what: String; var text: String; var state: TaskState; var agent: String; var computer: String; var session: String?; var folder: String? }
    struct Item { var number: Int; var project: String; var title: String; var state: TaskState; var status: String; var created: Int64; var touched: Int64; var links: [String] = [] }

    enum Mode: String { case up, down, refused }
    var mode = Mode.up
    var entries: [Entry] = []
    var items: [Int: Item] = [:]
    var clock: () -> Int64 = { Engine.clock }
    /// Every call it got: method and path.
    var calls: [String] = []
    /// History entries in one answer, as the contract has it.
    var page = 500

    var call: TaskService.Call {
        { [self] method, path, body in try await answer(method, path, body) }
    }

    // MARK: The contract

    private func answer(_ method: String, _ path: String, _ body: Data?) throws -> (status: Int, data: Data) {
        calls.append("\(method) \(path)")
        func json(_ status: Int, _ o: [String: Any]) -> (status: Int, data: Data) { (status, (try? JSONSerialization.data(withJSONObject: o)) ?? Data()) }
        func failed(_ status: Int, _ code: String) -> (status: Int, data: Data) { json(status, ["error": code, "code": code]) }
        if mode == .down { throw URLError(.cannotConnectToHost) }
        if mode == .refused { return failed(401, "unauthorized") }
        let parts = path.split(separator: "?", maxSplits: 1).map(String.init), route = parts[0].split(separator: "/").map(String.init)
        if method == "GET", route == ["changes"] {
            let since = parts.count > 1 ? Int(parts[1].replacingOccurrences(of: "since=", with: "")) ?? -1 : 0
            guard since >= 0 else { return failed(400, "bad_request") }
            guard since <= entries.count else { return failed(409, "cursor_ahead") }
            let new = entries[since...].prefix(page), end = since + new.count
            return json(200, ["cursor": end, "more": end < entries.count, "stalled_after_days": 3,
                              "tasks": Set(new.map(\.task)).sorted().map { n in object(items[n]!, history: new.filter { $0.task == n }) }])
        }
        if method == "POST", route.count == 3, route[0] == "tasks", let n = Int(route[1]) {
            guard items[n] != nil else { return failed(404, "not_found") }
            let b = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:], by = b["by"] as? [String: Any] ?? [:], text = b["text"] as? String ?? ""
            guard route[2] == "note", let agent = by["agent"] as? String, !text.isEmpty, text.utf16.count <= 1000 else { return failed(400, "bad_request") }
            act(n, "noted", text, agent: agent, computer: "studio", session: by["session"] as? String)
            return json(200, ["task": object(items[n]!)])
        }
        return failed(404, "no_route")
    }

    private func object(_ t: Item, history: [Entry]? = nil) -> [String: Any] {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func time(_ ms: Int64) -> String { f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000)) }
        var o: [String: Any] = ["number": t.number, "project": t.project, "title": t.title, "state": t.state.rawValue, "status": t.status, "created_at": time(t.created), "touched_at": time(t.touched),
                                "stalled": t.state == .doing && clock() - t.touched >= 3 * 86_400_000, "links": t.links]
        if let history {
            o["history"] = history.map { e in
                ["at": time(e.at), "what": e.what, "text": e.text, "state": e.state.rawValue, "agent": e.agent, "computer": e.computer, "session": e.session ?? NSNull(), "folder": e.folder ?? NSNull()] as [String: Any]
            }
        }
        return o
    }

    // MARK: What an agent does there

    func create(_ n: Int, _ title: String, project: String, _ state: TaskState = .doing, _ text: String = "", at: Int64? = nil, agent: String = "claude", computer: String = "studio", session: String? = nil) {
        let at = at ?? clock()
        items[n] = Item(number: n, project: project, title: title, state: state, status: text, created: at, touched: at)
        entries.append(Entry(task: n, at: at, what: "created", text: text, state: state, agent: agent, computer: computer, session: session.map { "orca_session_id:\($0)" }))
    }

    /// `what`: as in the history.
    func act(_ n: Int, _ what: String, _ text: String = "", at: Int64? = nil, agent: String = "claude", computer: String = "studio", session: String? = nil) {
        guard var t = items[n] else { return }
        let at = at ?? clock(), to: TaskState? = ["took": .doing, "waits": .you, "finished": .done, "parked": .parked, "dropped": .dropped, "reopened": .doing][what]
        var said = text
        switch what {
        case "renamed": said = "\(t.title) → \(text)"; t.title = text
        case "linked": t.links.append(text)
        case "noted": if [.todo, .doing, .parked].contains(t.state) { t.status = String(text.prefix { !$0.isNewline }.prefix(200)) }
        default: t.status = String(text.prefix { !$0.isNewline }.prefix(200))
        }
        t.state = to ?? t.state
        t.touched = at
        items[n] = t
        entries.append(Entry(task: n, at: at, what: what, text: said, state: t.state, agent: agent, computer: computer, session: session.map { "orca_session_id:\($0)" }))
    }

    // MARK: Invented tasks

    static func demo(now: Int64) -> DemoTaskService {
        let s = DemoTaskService(), m: Int64 = 60_000, h = 60 * m, d = 24 * h
        typealias E = (ago: Int64, what: String, text: String, chat: String?)
        func task(_ n: Int, _ title: String, _ project: String, starts state: TaskState = .doing, by: String = "claude", on: String = "studio", _ events: [E]) {
            s.create(n, title, project: project, state, events[0].text, at: now - events[0].ago, agent: by, computer: on, session: events[0].chat)
            for e in events.dropFirst() { s.act(n, e.what, e.text, at: now - e.ago, agent: by, computer: on, session: e.chat) }
        }
        task(118, "Redesign the checkout in three steps", "web-shop", [
            (2 * d, "created", "Splitting the page into cart, shipping and payment", "c-main-new"),
            (26 * h, "linked", "https://github.com/acme/web-shop/pull/42", "c-main-new"),
            (25 * h, "noted", "The split is ready for review; the cart totals are next", "c-main-new"),
            (3 * h, "linked", "https://github.com/acme/web-shop/pull/57", "c-cart"),
            (40 * m, "noted", "Totals show the tax per line.\nThe payment step still uses the old provider.", "c-cart"),
        ])
        task(121, "Rotate the payment signing keys", "payments-api", [
            (3 * h, "created", "Listing every service that signs with the old key", "c-keys"),
            (90 * m, "noted", "The new keys work behind a flag; nothing uses them yet", "c-keys"),
            (2 * m, "waits", "Decide where the new keys live: one shared vault, or a store per service", "c-keys"),
        ])
        task(119, "Brand and price filters in search", "web-shop", by: "codex", [
            (6 * h, "created", "", "c-filters"),
            (50 * m, "linked", "https://github.com/acme/web-shop/pull/61", "c-filters"),
            (45 * m, "waits", "Review PR #61: both filters are in, with tests", "c-filters"),
        ])
        task(112, "Fix the flaky tests on the slow runner", "payments-api", on: "build-server", [
            (6 * d, "created", "Finding out why CI fails half the time", "c-flaky"),
            (5 * d, "noted", "The retry helper times out after three attempts", "c-flaky"),
        ])
        task(109, "Import the old customer list", "back-office", on: "laptop", [
            (9 * d, "created", "Reading the spreadsheet", "gone-1"),
            (8 * d, "noted", "2,300 of 4,100 rows read; the rest have no e-mail", "gone-1"),
        ])
        task(120, "Countdown for the promo's last day", "web-shop", starts: .todo, [(5 * h, "created", "Starts once the summer banner is out", "c-promo")])
        task(104, "Move the FAQ to the help page", "web-shop", starts: .todo, [(9 * d, "created", "", "gone-2")])
        task(101, "Partial refunds", "payments-api", [
            (14 * d, "created", "Refund one line of an order first", "c-refunds"),
            (10 * d, "linked", "https://github.com/acme/payments-api/releases/tag/v2.3.0", "c-refunds"),
            (9 * d, "parked", "One line is out in v2.3.0; the shipping alone waits for the keys", "c-refunds"),
        ])
        task(116, "Validate coupon codes on the server", "web-shop", [
            (4 * d, "created", "", "c-coupons"), (3 * d + h, "linked", "https://github.com/acme/web-shop/pull/53", "c-coupons"),
            (3 * d + h, "linked", "https://preview.example.com/coupons", "c-coupons"), (3 * d, "finished", "Merged in PR #53 and live", "c-coupons"),
        ])
        task(117, "Holiday notice in the footer", "web-shop", [(6 * d, "created", "", "gone-3"), (5 * d, "finished", "The notice is in the footer since the last release", "gone-3")])
        task(110, "Points for every purchase", "web-shop", [(16 * d, "created", "Counting the points of each order", "c-coupons"), (4 * d, "dropped", "The points would cost more than they bring back", "c-coupons")])
        // A long one: more history than the page opens with.
        var index: [E] = [(12 * d, "created", "Building the index", "c-search")]
        for i in 1...13 { index.append((12 * d - Int64(i) * 20 * h, "noted", "Index part \(i) of 13 is built", "c-search")) }
        index.append((5 * h, "noted", "The index is ready; the page still uses the old search", "c-search"))
        task(115, "Rewrite the product search", "web-shop", index)
        s.entries.sort { $0.at < $1.at }
        return s
    }
}

extension Demo {
    /// `POST /android/demo {service}` or `{task, what, text}` (`--demo-task-service` only): the invented service stops answering (`down`),
    /// refuses the token (`refused`) or is back (`up`); or an agent touches a task there. nil: the request is not about it.
    @MainActor
    static func serve(_ body: Data, _ demo: DemoTaskService, _ service: TaskService?) async -> Site.Response? {
        struct Body: Decodable { var service: String?; var task: Int?; var what: String?; var text: String? }
        guard let b = try? JSONDecoder().decode(Body.self, from: body), b.service != nil || b.task != nil else { return nil }
        if let m = b.service.flatMap(DemoTaskService.Mode.init) { demo.mode = m }
        if let n = b.task, let what = b.what { demo.act(n, what, b.text ?? "") }
        await service?.sync()
        return AndroidCenter.json(["ok": true])
    }
}
