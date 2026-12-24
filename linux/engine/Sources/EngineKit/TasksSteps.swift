import Foundation

// The tasks' ledger, what the engine reads in the words themselves so that it does not change from one call to the next
// (docs/tasks.md, "Steps"): whether a text gives a sequence, and which steps a merge or a release covers.
// shortcut: the words are Portuguese and English, the app's languages; in another one a plan needs numbered lines.

enum TaskSteps {
    static func has(_ pattern: String, _ s: String) -> Bool { s.range(of: "(?i)" + pattern, options: .regularExpression) != nil }

    static let unit = #"(?:fase|etapa|passo|parte|phase|stage|step|part)s?"#
    /// Words that put things in order.
    static let order = #"\b(?:primeir[oa]|depois|em seguida|por fim|por [uú]ltimo|first|then|after that|afterwards|finally|lastly|"# + unit + #")\b"#
    /// An agent says that only the person can do what is left.
    static let needsHim = #"\b(?:faltam? (?:s[oó] |apenas )?(?:voc[eê]|vc|a? ?sua|o? ?seu)|s[oó] voc[eê]|(?:preciso|precisa|depende|esperando|aguardando|espero|aguardo) (?:s[oó] )?(?:d[aeo] |[ao] |que )?(?:sua|seu|voc[eê])|(?:needs?|waiting (?:for|on)|awaiting) (?:only )?your?|only you|you (?:need|have) to)\b"#
    /// The person asks for a plan or a proposal.
    static let asksPlan = #"\b(?:plan\w*|proposta|prop[oõ]\w*|propos\w*|suger\w*|sugest\w*|suggest\w*|roadmap|estrat[eé]gia|strategy|"# + unit + #")\b"#
    /// A clause about what is still to come.
    static let ahead = #"\b(?:falta\w*|resta\w*|ainda|pr[oó]xim\w+|em seguida|depois|vou|sigo|quando|sem|n[aã]o|menos|exceto|next|still|left|missing|remain\w*|pending|later|will|not|without|except|until)\b|n't\b"#
    static let landing = #"\b(?:merge|merged|released?|shipped|publi(?:cad|que)\w*|published|no ar|live|is out|are out|lan[cç]ad\w+|saiu|sa[ií]ram|em produ[cç][aã]o|in production)\b"#

    /// The items of the one numbered list of `s` ("1. …", "Phase 1: …"), in order; empty when it has none, or several.
    static func list(_ s: String) -> [String] {
        let marker = #"(?:(?:^|\n)[ \t>*_#-]*(?:"# + unit + #"[ \t]+)?(\d{1,2})[ \t]*[*_]*[.):–—-]|(?<![\w(])"# + unit + #"[ \t]+(\d{1,2})[*_]*[:–—])[*_]*[ \t]+"#
        guard let re = try? NSRegularExpression(pattern: marker, options: .caseInsensitive) else { return [] }
        let ns = s as NSString, hits = re.matches(in: s, range: NSRange(location: 0, length: ns.length))
        let numbers = hits.map { m in Int(ns.substring(with: m.range(at: m.range(at: 1).location == NSNotFound ? 2 : 1))) ?? 0 }
        guard hits.count > 1, hits.count <= 30, numbers == Array(1...hits.count) else { return [] }
        let items = hits.enumerated().map { n, m -> String in
            let from = NSMaxRange(m.range), to = n + 1 < hits.count ? hits[n + 1].range.location : ns.length
            let line = ns.substring(with: NSRange(location: from, length: max(0, to - from))).split(separator: "\n").first.map(String.init) ?? ""
            let first = line.replacingOccurrences(of: #"[*_`]"#, with: "", options: .regularExpression).components(separatedBy: ". ")[0]
            return InboxAI.clip(first.trimmingCharacters(in: CharacterSet(charactersIn: " .;,:")), 160)
        }
        return items.contains { $0.isEmpty || $0.hasSuffix("?") } ? [] : items
    }

    /// How many times it says what comes first, next or last.
    static func orders(_ s: String) -> Int { TaskText.all("(?i)" + order, s).count }

    static func sequence(_ s: String) -> Bool { has(order, s) || !list(s).isEmpty }

    /// "Portuguese" or "English", from the person's words when they are enough, else from everybody's; nil when unsure.
    static func language(_ lines: [TaskLine]) -> String? {
        func of(_ s: String) -> String? {
            let pt = TaskText.all(#"(?i)\b(que|para|pra|n[aã]o|uma?|com|est[aá]|d[ao]s?|n[ao]s?|e|é|os?|isso|voc[eê])\b"#, s).count
            let en = TaskText.all(#"(?i)\b(the|and|is|are|it|to|of|for|with|that|this|you|how|in|on|an|my)\b"#, s).count
            return max(pt, en) < 2 || abs(pt - en) * 3 < pt + en ? nil : pt > en ? "Portuguese" : "English"
        }
        return of(lines.filter { $0.who == .person }.map(\.text).joined(separator: "\n")) ?? of(lines.filter { $0.who != .fact }.map(\.text).joined(separator: "\n"))
    }

    /// Beginnings of words, so "copied" is near "copy" and "pedidos" is "pedido".
    static func stems(_ s: String) -> Set<String> { Set(Tasks.words(s).map { String($0.prefix($0.count > 5 ? 5 : max(3, $0.count - 1))) }) }

    /// How much of `title` is in `text`, 0 to 1.
    static func within(_ title: String, _ text: String) -> Double {
        let t = stems(title)
        return t.isEmpty ? 0 : Double(t.intersection(stems(text)).count) / Double(t.count)
    }

    /// Most of these steps are in the words of `text`.
    static func from(_ titles: [String], _ text: String) -> Bool {
        !titles.isEmpty && titles.filter { within($0, text) >= 0.5 }.count * 2 >= titles.count
    }

    /// What a message says of a plan's steps (numbers count from 0).
    struct Says { var over: Set<Int> = [], ahead: Set<Int> = [], all = false, more = false }

    /// `reported`: only what a clause says is out or done counts, not every step the message names.
    static func says(_ text: String, title: String, steps: [String], reported: Bool = false) -> Says {
        var out = Says()
        // "The site in six phases" is the site.
        let work = title.replacingOccurrences(of: "(?i)\\b(?:em|in) (?:\\w+ )?" + unit + "\\b", with: "", options: .regularExpression)
        for c in clauses(text) {
            let over = has(landing, c) || has(#"\b(?:done|ready|finished|pront[ao]s?|feit[ao]s?|conclu[ií]d[ao]s?|complet\w+)\b|[✅✓]|#\d"#, c)
            let named = Set(steps.indices.filter { within(steps[$0], c) >= 0.5 }).union(numbered(c).filter(steps.indices.contains))
            if has(ahead, c) || c.hasSuffix("?") {
                out.ahead.formUnion(named)
                if !c.hasSuffix("?") { out.more = true }
            } else if over || !reported && numbered(c).isEmpty { // "Phase 3: move everyone" only names it
                out.over.formUnion(named)
                if has(#"\b(?:tod[ao]s (?:as |os )?|all (?:the |of the )?|every |as |os |the )(?:\w+ )?"# + unit + #"\b"#, c) && numbered(c).isEmpty
                    || has(#"\b(?:complet[ao]|inteir[ao]|complete|whole|entire)\b"#, c) && within(work, c) >= 0.5 { out.all = true }
            }
        }
        out.over.subtract(out.ahead)
        return out
    }

    /// "Phase 2", "phases 1 and 3", "fases 1 a 6".
    static func numbered(_ s: String) -> Set<Int> {
        var out: Set<Int> = []
        for m in TaskText.all(#"(?i)\b"# + unit + #"\s+(\d{1,2}(?:\s*(?:,|e|a|and|to|-|–)\s*\d{1,2})*)\b"#, s) {
            let n = TaskText.all(#"\d+"#, m).compactMap(Int.init)
            if n.count == 2, n[0] <= n[1], has(#"\d\s*(?:a|to|-|–)\s*\d"#, m) { out.formUnion((n[0]...n[1]).map { $0 - 1 }) } else { out.formUnion(n.map { $0 - 1 }) }
        }
        return out
    }

    static func clauses(_ s: String) -> [String] {
        TaskText.all(#"(?:[^.!?;\n]|[.](?=\S))+[?]?"#, s).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// What a line says is out: `v1.2.0` or `PR #12`, the release first; nil when it reports neither.
    static func landed(_ l: TaskLine) -> (proof: String, release: Bool)? {
        if let link = l.link { return link.landed ? (link.proof, link.kind == "release") : nil }
        guard l.who == .agent || l.who == .mail else { return nil }
        let said = clauses(l.text).filter { has(landing, $0) && !$0.hasSuffix("?") && !has(ahead, $0) }.joined(separator: "\n")
        if let v = TaskText.first(#"\bv?\d+\.\d+\.\d+[\w+-]*|\bv\d+(?:\.\d+)?\b"#, said) { return (v, true) }
        return TaskText.first(#"#\d+"#, said).map { ("PR \($0)", false) }
    }
}

extension Tasks {
    /// Keeps the steps of a change only when somebody gave them as a sequence: the person, or an agent whose plan was asked
    /// for or accepted. From a numbered list they take its own titles, all of them, so two readings give the same steps.
    /// How an agent went about one request is not a sequence of the person's.
    func sequence(_ c: inout TaskChange, _ l: TaskLine, _ t: LedgerTask, _ piece: TaskPiece, new: Bool, offers: [String]) {
        // A list with no steps yet has no numbers: the model counted its own.
        if t.steps.isEmpty { for i in c.steps.indices where !c.steps[i].title.isEmpty { c.steps[i].n = 0 } }
        let fresh = c.steps.filter { s in s.n == 0 && !s.title.isEmpty && !t.steps.contains { Self.words($0.title) == Self.words(s.title) } }
        let titles = fresh.map(\.title)
        func refuse() {
            c.steps.removeAll { s in s.n == 0 && titles.contains(s.title) }
            if t.steps.isEmpty { c.links = c.links.map { .init(ref: $0.ref) } }
            if c.plan { c.plan = false; if c.state == .you, !l.text.contains("?") { c.state = nil; c.expects = "" } }
        }
        func take(_ source: String, whole: Bool = true) {
            let items = TaskSteps.list(source)
            guard whole, t.steps.isEmpty, !items.isEmpty else { return }
            c.steps = items.enumerated().map { n, title in .init(title: title, done: fresh.count == items.count && fresh[n].done) }
        }
        let i = piece.lines.firstIndex { $0.id == l.id } ?? 0
        let earlier = [piece.before].compactMap { $0 } + piece.lines[..<i]
        switch l.who {
        case .person, .mail:
            if !t.steps.isEmpty {
                // One more for a plan still open, in the person's words.
                if l.who == .mail || t.state == .done || !TaskSteps.from(titles, l.text) { refuse() }
                return
            }
            // Their own order counts also when the model wrote its parts in other words.
            if !fresh.isEmpty, TaskSteps.sequence(l.text), TaskSteps.from(titles, l.text) || titles.count > 1 && titles.count <= TaskSteps.orders(l.text) + 1 && TaskSteps.orders(l.text) > 1 { return take(l.text) }
            guard l.who == .person else { return refuse() }
            // Accepted: the agent's message just before, or an offer still open.
            let own = TaskSteps.within(c.title.isEmpty ? t.title : c.title, l.text) >= 0.5
            if let p = earlier.last(where: { $0.who == .agent }), TaskSteps.sequence(p.text), new || t.state != .doing || p.text.contains("?") {
                if fresh.isEmpty {
                    if new, !own, TaskSteps.has(#"\b(?:"# + TaskSteps.unit + #"|ordem|order|plano?)\b"#, p.text) { take(p.text) }
                    return
                }
                if TaskSteps.from(titles, p.text) { return take(p.text, whole: !TaskSteps.has(#"\d|\b(?:s[oó]|apenas|menos|only|just|except)\b"#, l.text)) }
            }
            if let o = offers.first(where: { TaskSteps.from(titles, $0) }), TaskSteps.sequence(o) || titles.count > 1 && o.contains(",") { return }
            // The plan they ask for here, with the phases of its answer.
            if !fresh.isEmpty, TaskSteps.has(TaskSteps.asksPlan, l.text), let a = Self.answer(to: l, in: piece), TaskSteps.sequence(a.text), TaskSteps.from(titles, a.text) {
                c.plan = true
                return take(a.text)
            }
            if !fresh.isEmpty { refuse() }
        case .agent, .fact:
            let asker = earlier.last { $0.who == .person }, asked = asker.map { TaskSteps.has(TaskSteps.asksPlan, $0.text) } ?? false
            if fresh.isEmpty, !c.plan {
                // The plan they asked for, its phases left out by the model.
                guard l.who == .agent, c.state != .done, let asker, t.steps.isEmpty, t.history.first?.item == asker.item, TaskSteps.has(#"\b(?:plan|plano|proposal|proposta)\b"#, asker.text),
                      !TaskSteps.list(l.text).isEmpty else { return }
                if c.state == nil { c.state = .you }
            }
            let proposed = c.state == .you && l.text.contains("?") && !fresh.contains(where: \.done)
            guard t.steps.isEmpty, l.who == .agent, TaskSteps.sequence(l.text), asked || proposed else { return refuse() }
            c.plan = true
            take(l.text)
        }
    }

    /// A "new" task that waits on the person for what a listed one already waits for.
    static func same(_ t: LedgerTask, _ c: TaskChange, expects: String) -> Bool {
        let a = TaskSteps.stems(t.expects), b = TaskSteps.stems(expects), numbers = { (s: Set<String>) in s.filter { $0.first!.isNumber } }
        guard min(a.count, b.count) >= 3, numbers(a).isEmpty || numbers(b).isEmpty || !numbers(a).isDisjoint(with: numbers(b)) else { return false }
        return Double(a.intersection(b).count) / Double(min(a.count, b.count)) >= 0.6 && TaskSteps.within(c.title, "\(t.title) \(t.expects) \(t.status)") >= 0.5
    }

    /// A step the model ticks stays open while its pull request is, and when the line only says it is still to come, or names
    /// other steps and not this one.
    static func ticks(_ n: Int, _ c: TaskChange, _ l: TaskLine, _ t: LedgerTask) -> Bool {
        if l.who == .person { return true }
        if t.links.contains(where: { $0.step == n + 1 && ["open", "draft"].contains($0.state) }) { return false }
        guard l.who != .fact else { return true }
        let s = TaskSteps.says(l.text, title: t.title, steps: t.steps.map(\.title))
        if s.all || s.over.contains(n) { return true }
        return !s.ahead.contains(n) && s.over.isEmpty && (c.steps.filter(\.done).count == 1 || TaskSteps.landed(l) != nil)
    }

    /// A merge or a release that covers what is left of a plan, when the model calls the task done: nothing the line names as
    /// still to come, and not a part of the steps only.
    static func covers(_ l: TaskLine, _ t: LedgerTask) -> Bool {
        guard let out = TaskSteps.landed(l), !t.links.contains(where: { $0.step != nil && $0.proof == out.proof }) else { return false }
        let s = TaskSteps.says(l.text, title: t.title, steps: t.steps.map(\.title)), left = t.steps.indices.filter { !t.steps[$0].done || t.steps[$0].at == l.at }
        if s.all { return true }
        guard !s.more, s.ahead.isEmpty, TaskSteps.numbered(l.text).isEmpty else { return false }
        let named = left.filter(s.over.contains).count
        return named == 0 ? out.release : named * 2 >= left.count
    }

    func tick(_ t: inout LedgerTask, _ n: Int, _ proof: String, _ l: TaskLine, _ sid: String) {
        guard !t.steps[n].done, l.at > t.steps[n].personAt ?? .min else { return }
        t.steps[n].done = true; t.steps[n].proof = proof; t.steps[n].at = l.at
        t.history.append(TaskEvent(at: l.at, by: l.who.rawValue, what: "step", step: t.steps[n].title, text: proof, chat: sid, item: l.item))
    }

    /// Reads the piece's merges and releases against the open plans, whatever the model ticked: the steps they name are done,
    /// and with the last of them the task. `given`: the line that wrote a plan down does none of it.
    func shipped(_ piece: TaskPiece, _ sid: String, _ about: [String: Set<String>], given: [String: Int]) -> [String] {
        var out: [String] = []
        for (i, l) in piece.lines.enumerated() {
            guard let landed = TaskSteps.landed(l) else { continue }
            for var t in listed(sid, piece) where i > given[t.id] ?? -1 && t.state != .done && t.askedAt < l.at && t.steps.contains(where: { !$0.done }) {
                let s = TaskSteps.says(l.text, title: t.title, steps: t.steps.map(\.title), reported: !landed.release)
                let its = l.task == t.id || about[t.id]?.contains(l.id) == true || t.links.contains { $0.proof == landed.proof }
                let named = s.all && its ? Set(t.steps.indices) : s.over.filter { its || Self.words(t.steps[$0].title).count > 1 && TaskSteps.within(t.steps[$0].title, l.text) == 1 }
                let before = t
                for n in named.sorted() where Self.ticks(n, TaskChange(task: "", evidence: l.id), l, t) { tick(&t, n, landed.proof, l, sid) }
                guard t != before else { continue }
                // What was said of it since (a question, his "not now") was about something that is done.
                if t.steps.allSatisfy(\.done), Self.finishes(t, l), !s.more, !l.text.contains("?"), t.state != .you || t.stateAt < l.at, l.at > t.personAt ?? .min {
                    let since = max(t.stateAt, l.at)
                    move(&t, .done, TaskEvent(at: l.at, by: l.who.rawValue, what: "state", text: landed.proof, chat: sid, item: l.item))
                    t.stateAt = since
                }
                t.touchedAt = max(t.touchedAt, l.at)
                tasks[t.id] = t
                out.append(t.id)
            }
        }
        return out
    }

    /// Finished in a turn whose answer says that only the person can do what is left: it waits on them, with those words, also
    /// when the model called it done or a merge finished it.
    func waits(_ piece: TaskPiece, _ sid: String) -> [String] {
        var turn: [TaskLine] = [], out: [String] = []
        for (n, l) in piece.lines.enumerated() {
            if l.who == .person || l.who == .mail { turn = [] }
            turn.append(l)
            guard l.who == .agent, n + 1 == piece.lines.count || [.person, .mail].contains(piece.lines[n + 1].who),
                  let ask = TaskSteps.clauses(l.text).first(where: { TaskSteps.has(TaskSteps.needsHim, $0) && !$0.hasSuffix("?") }) else { continue }
            let ended = listed(sid, piece).filter { t in
                t.state == .done && t.history.last { $0.state != nil && $0.what == "state" }.map { e in e.by != "app" && turn.contains { $0.item == e.item } } == true && l.at > t.personAt ?? .min
            }
            let about = l.text.components(separatedBy: "\n\n").first { $0.contains(ask) } ?? ask
            guard var t = ended.last(where: { t in TaskSteps.within(t.title, about) >= 0.3 || t.links.contains { about.contains($0.ref) } }) else { continue }
            move(&t, .you, TaskEvent(at: l.at, by: "agent", what: "state", text: Self.quote(ask, l.text), chat: sid, item: l.item))
            t.expects = InboxAI.clip(ask, 400)
            t.touchedAt = max(t.touchedAt, l.at)
            tasks[t.id] = t
            out.append(t.id)
        }
        return out
    }

    /// One thing only the person can do for several finished tasks (a release that carries them) waits once, on the last asked;
    /// the others are done.
    func once(_ sid: String) -> [String] {
        var out: [String] = []
        let waiting = listed(sid).filter { t in
            t.state == .you && t.steps.allSatisfy(\.done) && t.links.contains(where: \.landed) && t.links.allSatisfy { $0.final || $0.kind == "release" }
        }
        for (n, t) in waiting.enumerated() {
            guard let o = waiting[(n + 1)...].first(where: { $0.touchedAt == t.touchedAt && Self.alike($0.expects, t.expects) >= 0.5 }),
                  let e = o.history.last(where: { $0.state == .you }) else { continue }
            var t = t
            move(&t, .done, e)
            tasks[t.id] = t
            out.append(t.id)
        }
        return out
    }
}
