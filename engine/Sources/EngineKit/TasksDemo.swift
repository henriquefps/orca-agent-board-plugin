import AgentBoardCore
import Foundation

// `--demo`: an invented ledger on the demo board's chats, in memory: several projects, every state, a plan with steps, a
// task in three chats, one that waits on another chat, a suggested merge, one whose chat stopped, and enough old ones to go through.

/// The demo's reader: takes a moment and changes nothing, so a history can be started, followed and stopped. Of a comment it
/// knows a question ("?"), "done", "later", "won't" and "fail".
struct DemoTaskReader: TaskReader {
    func read(_ i: TaskInput, model: String) async throws -> TaskAnswer {
        try await Task.sleep(nanoseconds: 700_000_000)
        return TaskAnswer(changes: [], offers: [])
    }

    func comment(_ i: TaskCommentInput, model: String) async throws -> TaskCommentAnswer {
        try await Task.sleep(nanoseconds: 700_000_000)
        func has(_ words: String) -> Bool { TaskSteps.has(#"\b(?:"# + words + #")\b"#, i.comment) }
        if has("fail") { throw InboxAIError(description: "HTTP 503") }
        if i.comment.contains("?") { return TaskCommentAnswer(ask: L("Where does this task stand now?")) }
        if has("won't|desisti") { return TaskCommentAnswer(state: .dropped, status: i.comment) }
        if has("done|feita|pronta") { return TaskCommentAnswer(state: .done, status: i.comment) }
        if has("later|depois") { return TaskCommentAnswer(state: .parked) }
        return TaskCommentAnswer(why: "The list already said so.")
    }
}

extension Tasks {
    static func demo(_ snap: BoardSnapshot, now: Int64) -> [LedgerTask] {
        let h: Int64 = 3_600_000, d = 24 * h
        typealias C = (sid: String, role: TaskRole, waiting: Int64?)
        typealias E = (ago: Int64, by: String, what: String, state: TaskState?, step: String?, text: String, chat: Int)
        func chat(_ c: C) -> TaskChat {
            var out = TaskChat(id: c.sid, role: c.role)
            out.waiting = c.waiting.map { now - $0 }
            if let w = snap.workspaces.first(where: { $0.agents.contains { $0.orcaSessionId == c.sid } }), let a = w.agents.first(where: { $0.orcaSessionId == c.sid }) {
                out.title = a.title ?? ""; out.cardId = a.id; out.machine = w.host; out.project = Inbox.project(w, snap); out.member = profileMemberKey(w)
            }
            return out
        }
        func link(_ ref: String, _ repo: String, _ state: String, step: Int? = nil) -> TaskLink? {
            var l = TaskLink(ref: ref, repo: repo, state: state); l?.step = step; return l
        }
        /// `events`: oldest first; each with the chat (its place in `chats`) it came from. The state is the last one's.
        func task(_ id: String, _ title: String, chats: [C], expects: String = "", status: String, steps: [(String, String?)] = [], links: [TaskLink?] = [], _ events: [E]) -> LedgerTask {
            let state = events.last { $0.state != nil && $0.what == "state" }
            var t = LedgerTask(id: "t-demo-\(id)", title: title, state: state?.state ?? .doing, stateAt: now - (state?.ago ?? 0), askedAt: now - events[0].ago, touchedAt: now - events[events.count - 1].ago)
            t.expects = expects; t.status = status
            t.chats = chats.map(chat)
            t.links = links.compactMap { $0 }
            t.steps = steps.map { s in TaskStep(title: s.0, done: s.1 != nil, proof: s.1, at: s.1.flatMap { p in events.last { $0.step == s.0 || $0.text == p }.map { now - $0.ago } }) }
            t.history = events.map { e in
                // The demo chat's own messages, so the app opens it at one.
                TaskEvent(at: now - e.ago, by: e.by, what: e.what, state: e.state, step: e.step, text: e.text, chat: e.by == "app" ? nil : chats[e.chat].sid,
                          item: e.by == "person" ? "u1" : e.by == "agent" ? "a1" : e.by == "mail" ? "m1" : nil)
            }
            return t
        }
        let shop = "acme/web-shop", pay = "acme/payments-api"
        var out = [
            task("checkout", "Redesign the checkout in three steps", chats: [("c-main-new", .asked, nil), ("c-cart", .works, 20 * 60_000), ("c-pay", .works, 48 * 60_000)],
                 status: "The split is in; cart totals and the payment step are with two other chats.",
                 steps: [("Split the page into cart, shipping and payment", "PR #42"), ("Cart totals with tax per line", nil), ("Payment step on the new provider", nil), ("Remove the old checkout", nil)],
                 links: [link("#42", shop, "merged", step: 1), link("#57", shop, "open", step: 2), link("#58", shop, "draft", step: 3)], [
                    (2 * d, "person", "state", .doing, nil, "go ahead with the three steps", 0),
                    (26 * h, "fact", "merged", nil, nil, "PR #42", 0),
                    (26 * h, "fact", "step", nil, "Split the page into cart, shipping and payment", "PR #42", 0),
                    (48 * 60_000, "fact", "handoff", nil, nil, "Payment step", 0),
                    (20 * 60_000, "fact", "handoff", nil, nil, "Cart totals", 0),
                 ]),
            task("keys", "Rotate the payment signing keys", chats: [("c-keys", .asked, nil)], expects: "Decide where the new keys live: one shared vault, or a store per service.",
                 status: "The new keys work behind a flag; nothing uses them yet.", [
                    (3 * h, "person", "state", .doing, nil, "rotate the keys before Friday", 0),
                    (2 * 60_000, "agent", "state", .you, nil, "Which key store should the new keys go to", 0),
                 ]),
            task("webhooks", "Retry failed payment webhooks", chats: [("c-hooks", .asked, nil), ("c-flaky", .consulted, nil)], expects: "Add the new endpoint in the provider's dashboard and send a test event.",
                 status: "Retries are merged; the signature is not checked end to end yet.", links: [link("#60", pay, "merged")], [
                    (9 * d, "person", "state", .doing, nil, "yes, with the dead-letter list", 0),
                    (8 * d + 2 * h, "fact", "handoff", nil, nil, "Fix flaky tests", 0),
                    (8 * d + h, "mail", "answered", nil, nil, "Fix flaky tests", 0),
                    (8 * d, "fact", "merged", nil, nil, "PR #60", 0),
                    (8 * d - h, "agent", "state", .you, nil, "In the payment provider's dashboard, add the endpoint", 0),
                 ]),
            task("filters", "Brand and price filters in search", chats: [("c-filters", .asked, nil)], expects: "Review PR #61.", status: "Both filters are in, with tests.", links: [link("#61", shop, "open")], [
                (6 * h, "person", "state", .doing, nil, "add the brand filter too", 0),
                (45 * 60_000, "agent", "state", .you, nil, "PR #61 is open for your review", 0),
            ]),
            task("flaky", "Fix the flaky tests on the slow runner", chats: [("c-flaky", .asked, nil)], status: "The retry helper still times out after three attempts.", links: [link("#55", pay, "open")], [
                (5 * h, "person", "state", .doing, nil, "find out why CI fails half the time", 0),
            ]),
            task("price", "Compare the promo price with competitors", chats: [("c-price", .asked, nil), ("b-res-home", .consulted, 3 * h)], status: "Waits on the Researcher's numbers.", [
                (4 * h, "person", "state", .doing, nil, "ask the Researcher and compare", 0),
                (3 * h, "fact", "handoff", nil, nil, "Home", 0),
            ]),
            task("countdown", "Countdown for the promo's last day", chats: [("c-promo", .asked, nil)], status: "Starts once the summer banner is out.", [
                (2 * d, "person", "state", .todo, nil, "yes, but after the banner", 0),
            ]),
            task("prices-table", "Check the promo price against competitors", chats: [("b-res-plans", .asked, nil)], status: "Queued after the hosting plans.", [
                (30 * h, "person", "state", .todo, nil, "then look at the promo prices", 0),
            ]),
            task("refunds", "Partial refunds in three phases", chats: [("c-refunds", .asked, nil)], status: "Phase 1 shipped in v2.3.0; phases 2 and 3 never started.",
                 steps: [("Refund one line of an order", "v2.3.0"), ("Refund the shipping alone", nil), ("Show refunds in the monthly report", nil)], links: [link("#51", pay, "merged", step: 1), link("v2.3.0", pay, "published", step: 1)], [
                    (14 * d, "person", "state", .doing, nil, "start with phase 1", 0),
                    (11 * d, "fact", "merged", nil, nil, "PR #51", 0),
                    (10 * d, "fact", "released", nil, nil, "v2.3.0", 0),
                    (10 * d, "fact", "step", nil, "Refund one line of an order", "v2.3.0", 0),
                    (9 * d, "person", "state", .parked, nil, "leave the rest for now, the keys come first", 0),
                 ]),
            task("search", "Rewrite the product search", chats: [("c-search", .asked, nil)], status: "The index is ready; the page still uses the old search.", links: [link("#49", shop, "merged")], [
                (13 * d, "person", "state", .doing, nil, "let's rewrite it", 0),
                (12 * d, "person", "state", .parked, nil, "not now", 0),
            ]),
            task("loyalty", "Points for every purchase", chats: [("c-coupons", .asked, nil)], status: "Given up: the points would cost more than they bring back.",
                 steps: [("Count the points of each order", "PR #46"), ("Spend them at checkout", nil), ("A page with the balance", nil)], links: [link("#46", shop, "merged", step: 1)], [
                    (16 * d, "person", "state", .doing, nil, "yes, start with counting them", 0),
                    (15 * d, "fact", "merged", nil, nil, "PR #46", 0),
                    (15 * d, "fact", "step", nil, "Count the points of each order", "PR #46", 0),
                    (4 * d, "person", "state", .dropped, nil, "I won't do the points any more, they cost more than they bring back", 0),
                 ]),
            task("coupons", "Validate coupon codes on the server", chats: [("c-coupons", .asked, nil)], status: "Merged and live.", links: [link("#53", shop, "merged")], [
                (4 * d, "person", "state", .doing, nil, "go ahead", 0),
                (3 * d, "fact", "merged", nil, nil, "PR #53", 0),
                (3 * d, "fact", "state", .done, nil, "PR #53", 0),
            ]),
            task("banner", "Promo banner behind a flag", chats: [("c-promo", .asked, nil)], status: "Live on every page.", links: [link("#47", shop, "merged"), link("#48", shop, "merged")], [
                (5 * d, "person", "state", .doing, nil, "build the promo banner", 0),
                (2 * d, "fact", "merged", nil, nil, "PR #48", 0),
                (2 * d, "app", "state", .done, nil, "", 0),
            ]),
            task("survey", "Draft the onboarding survey", chats: [("b-res-survey", .asked, nil)], status: "Five product questions, ready to send.", [
                (30 * h, "person", "state", .doing, nil, "keep it to the product questions", 0),
                (90 * 60_000, "agent", "state", .done, nil, "Draft ready", 0),
            ]),
        ]
        // Its chat was closed since.
        var shut = task("holiday", "Holiday notice in the footer", chats: [("c-holiday", .asked, nil)], status: "Live since the last release.", [
            (6 * d, "person", "state", .doing, nil, "put a notice with the holiday hours in the footer", 0),
            (5 * d, "agent", "state", .done, nil, "The notice is in the footer", 0),
        ])
        if let home = out.first?.chats.first { shut.chats[0].title = "Holiday hours"; shut.chats[0].machine = home.machine; shut.chats[0].project = home.project; shut.chats[0].member = home.member }
        out.append(shut)
        // Left behind: asked, answered once, and not mentioned since.
        let old: [(id: String, title: String, state: TaskState, chat: String, days: Int64, expects: String, status: String, asked: String, last: String)] = [
            ("receipts", "Email receipts with the tax split", .you, "c-pay", 11, "Say if the tax goes per line or only in the total.", "The template is ready but not sent to anyone.", "receipts need the tax too", "Per line or only the total?"),
            ("sizes", "Size guide on the product page", .you, "c-filters", 12, "Send the size table for shoes.", "Clothes are in; shoes wait on the table.", "add a size guide", "I need the table for shoes"),
            ("dead-letter", "Alert when the dead-letter list grows", .you, "c-hooks", 15, "Pick the channel for the alert: e-mail or chat.", "The counter exists; nothing reads it yet.", "warn me when it grows", "Where should the alert go"),
            ("cart-merge", "Keep the cart after signing in", .you, "c-cart", 18, "Try it on the preview and say if it can be merged.", "Works on the preview.", "the cart is lost on sign in, fix it", "Can you try it on the preview?"),
            ("logs", "Shorter request logs", .you, "c-flaky", 21, "Say which fields may go.", "A list of the fields is in the chat.", "the logs are too long", "Which of these can go?"),
            ("faq", "Move the FAQ to the help page", .todo, "b-res-faq", 9, "", "Not started.", "later move the FAQ", ""),
            ("sitemap", "Sitemap for the new categories", .todo, "c-search", 16, "", "Not started.", "we also need a sitemap", ""),
            ("gift", "Gift cards at checkout", .parked, "c-coupons", 25, "", "Only the database table exists.", "leave gift cards for next year", ""),
        ]
        for o in old {
            var events: [E] = [(o.days * d, "person", "state", o.state == .you ? .doing : o.state, nil, o.asked, 0)]
            if o.state == .you { events.append((o.days * d - h, "agent", "state", .you, nil, o.last, 0)) }
            out.append(task(o.id, o.title, chats: [(o.chat, .asked, nil)], expects: o.expects, status: o.status, events))
        }
        if let i = out.firstIndex(where: { $0.id == "t-demo-prices-table" }) { out[i].suggest = "t-demo-price" }
        return out
    }
}
