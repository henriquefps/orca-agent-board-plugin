import Foundation
import Testing
@testable import EngineKit

/// The real reader, keeping what it proposed.
final class KeptReader: TaskReader, @unchecked Sendable {
    private let lock = NSLock()
    private var _changes: [(change: TaskChange, mail: Bool)] = []
    var changes: [(change: TaskChange, mail: Bool)] { lock.withLock { _changes } }
    let real = ClaudeTaskReader(key: TasksLiveTests.key)

    func read(_ i: TaskInput, model: String) async throws -> TaskAnswer {
        let a = try await real.read(i, model: model)
        lock.withLock { _changes += a.changes.map { c in (c, i.lines.first { $0.id == c.evidence }?.who == .mail) } }
        return a
    }
    func comment(_ i: TaskCommentInput, model: String) async throws -> TaskCommentAnswer { try await real.comment(i, model: model) }
}

/// The live check of mail (docs/tasks.md, "Which chats"): the real model on an invented chat with one listed task, where mail
/// asks for new work beside it (the task is left as it was) or is about it (it moves). Each chat stops at US$0.02. Off unless
/// `TASKS_LIVE=1`; a few cents: `TASKS_LIVE=1 skv run anthropic -- swift test --filter TasksMailLive`.
@MainActor
@Suite struct TasksMailLiveTests {
    static let mails: [(pt: Bool, about: Bool, type: String, subject: String, answer: String)] = [
        (true, false, "question", "Responda as três perguntas da proposta de frete grátis até o fim do dia.", "Respondi as três perguntas ao coordenador."),
        (true, false, "status", "Proposta: passar as imagens da loja para uma CDN. Pode fazer a migração e me avisar?", "Boa ideia. Vou começar a migração das imagens agora."),
        (true, false, "handoff", "O dono aprovou: atualize as dependências do projeto e abra um PR.", "Estou atualizando as dependências e já abro o PR."),
        (true, false, "question", "Me manda a lista dos endpoints da API? Estou escrevendo a documentação.", "Mandei a lista dos endpoints."),
        (false, false, "handoff", "Please review the mobile team's checkout pull request and report back.", "I reviewed it and sent two comments back."),
        (false, false, "status", "The owner asked that you also rotate the API keys before Friday.", "I'll rotate the keys today, starting with the payment one."),
        (false, false, "question", "How long do we keep the server logs? I need it for the privacy page.", "Told it: thirty days."),
        (false, false, "handoff", "Take over the invoice export: CSV and PDF, and tell me when it is ready.", "On it: the CSV export is half done."),
        (true, true, "question", "Na página de pontos, mostro em tabela ou em cartões? Só o dono decide.", "Preciso que você escolha: a página de pontos em tabela ou em cartões?"),
        (false, true, "question", "Should the points page show a table or cards? Only the owner can say.", "I need you to choose: should the points page show a table or cards?"),
    ]

    @Test(.enabled(if: TasksLiveTests.on)) func mailBesideAListedTaskIsNotGluedToIt() async {
        let runs = await withTaskGroup(of: (line: String, about: Bool, right: Bool, opened: Bool, usd: Double).self) { g in
            for n in Self.mails.indices { for _ in 0..<2 { g.addTask { @MainActor in await self.once(n) } } }
            return await g.reduce(into: []) { $0.append($1) }
        }
        print(runs.map(\.line).sorted().joined(separator: "\n"))
        let new = runs.filter { !$0.about }, about = runs.filter(\.about)
        print("\(TasksLiveTests.model): new work by mail left the listed task alone in \(new.filter(\.right).count) of \(new.count); mail about it moved it in \(about.filter(\.right).count) of \(about.count); "
            + "the model proposed a new task from mail in \(runs.filter(\.opened).count) of \(runs.count); US$\(String(format: "%.4f", runs.reduce(0) { $0 + $1.usd }))")
        #expect(runs.filter(\.right).count == runs.count)
    }

    func once(_ n: Int) async -> (line: String, about: Bool, right: Bool, opened: Bool, usd: Double) {
        let m = Self.mails[n], w = await TaskWorld(), title = m.pt ? "Página de pontos do cliente" : "Customer points page"
        w.board["other"] = (m.pt ? "Coordenação" : "Coordination", w.now)
        w.model.rules = [(m.pt ? "faz uma página" : "build a page", { l, _ in [TaskChange(task: "new", evidence: l, title: title, state: .doing, status: m.pt ? "A tabela dos pontos está pronta." : "The points table is ready.")] })]
        await w.read()
        w.turn("loja", m.pt ? "faz uma página com os pontos do cliente" : "build a page with the customer's points",
               m.pt ? "A tabela dos pontos está pronta, agora monto a página." : "The points table is ready, now I build the page.")
        await w.read()
        func shows() -> String { ["title", "state", "status", "expects"].map { w.list.values.first?[$0]?.string ?? "" }.joined(separator: " · ") + " · \(w.list.values.first?["chats"]?.array?.count ?? 0) chats, \(w.list.values.first?["history"]?.array?.count ?? 0) entries" }
        let before = shows(), spent = w.inbox.costs.total(from: 0).usd // the scripted turn's
        let reader = KeptReader()
        w.tasks.reader = reader
        w.tasks.setModel(TasksLiveTests.model)
        w.inbox.setLimit(spent + 0.02)
        w.turn("loja", mail: TaskWorld.mail(from: "other", type: m.type, id: "msg_x\(n)", m.subject),
               steps: [("orca orchestration reply --id msg_x\(n) --body ok", "Sent msg_r\(n)")], m.answer)
        await w.read()
        let usd = w.inbox.costs.total(from: 0).usd - spent
        // A stopped task already shows as waiting on the person: a moved one says for what.
        let moved = !(w.list.values.first?["expects"]?.string ?? "").isEmpty
        let right = usd > 0 && w.tasks.chats["loja"]?.seen == w.now && w.list.count == 1 && (m.about ? moved : shows() == before)
        let opened = reader.changes.contains { $0.mail && $0.change.task.hasPrefix("new") }
        return ("\(right ? "ok " : "BAD") \(m.about ? "about " : "beside") “\(m.subject)” → \(shows())\(opened ? " · proposed a new task" : "")", m.about, right, opened, usd)
    }
}
