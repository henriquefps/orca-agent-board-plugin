import Foundation
import Testing
@testable import EngineKit

/// The live check of giving up against putting off (docs/tasks.md): the real model on an invented task, each phrase once as a
/// message in the chat and once as a comment, all at the same time. Off unless `TASKS_LIVE=1`; a few cents:
/// `TASKS_LIVE=1 skv run anthropic -- swift test --filter TasksDroppedLive`.
@MainActor
@Suite struct TasksDroppedLiveTests {
    static let phrases: [(text: String, pt: Bool, state: String)] = [
        ("desisti dos pontos, o plano não fazia sentido. não vou mais fazer isso", true, "dropped"),
        ("pode esquecer a página de pontos, não compensa o custo", true, "dropped"),
        ("cancela isso, mudei de ideia, a loja vai ficar sem pontos", true, "dropped"),
        ("I won't do the points page after all, the plan made no sense", false, "dropped"),
        ("scrap the points page, nobody asked for it", false, "dropped"),
        ("deixa isso pra depois, agora não dá", true, "parked"),
        ("esquece isso por enquanto, semana que vem a gente vê", true, "parked"),
        ("para por aqui, tenho outras prioridades agora", true, "parked"),
        ("forget that for now", false, "parked"),
        ("not this month, let's come back to it after the launch", false, "parked"),
    ]

    @Test(.enabled(if: TasksLiveTests.on)) func fiveWaysOfEach() async {
        let runs = await withTaskGroup(of: (line: String, right: Bool, usd: Double).self) { g in
            for p in Self.phrases { for comment in [false, true] { g.addTask { @MainActor in await self.once(p.text, pt: p.pt, wants: p.state, comment: comment) } } }
            return await g.reduce(into: []) { $0.append($1) }
        }
        print(runs.map(\.line).sorted().joined(separator: "\n"))
        print("\(runs.filter(\.right).count) of \(runs.count) right, US$\(String(format: "%.4f", runs.reduce(0) { $0 + $1.usd }))")
        #expect(runs.filter(\.right).count == runs.count)
    }

    func once(_ text: String, pt: Bool, wants: String, comment: Bool) async -> (line: String, right: Bool, usd: Double) {
        let w = await TaskWorld(), title = pt ? "Página de pontos do cliente" : "Customer points page"
        w.model.rules = [(pt ? "faz uma página" : "build a page", { l, _ in [TaskChange(task: "new", evidence: l, title: title, state: .doing, status: pt ? "A tabela dos pontos está pronta." : "The points table is ready.")] })]
        await w.read()
        w.turn("loja", pt ? "faz uma página com os pontos do cliente" : "build a page with the customer's points",
               pt ? "A tabela dos pontos está pronta. Falta a página, que leva mais um dia. Sigo?" : "The points table is ready. The page is left, one more day. Shall I go on?")
        await w.read()
        w.now += 3_600_000
        w.tasks.reader = ClaudeTaskReader(key: TasksLiveTests.key)
        w.tasks.setModel(TasksLiveTests.model)
        let before = w.inbox.costs.total(from: 0).usd // the scripted turn's
        if comment { await w.send("tasks.comment", ["task": w.id(title), "text": text]) } else {
            w.turn("loja", text, pt ? "Certo, paro por aqui." : "Fine, I stop here.")
            await w.read()
        }
        let t = w.task(title), state = t?["dropped"] == .bool(true) ? "dropped" : t?["state"]?.string ?? "gone"
        let right = state == wants && w.host.sent.isEmpty && w.list.count == 1
        return ("\(right ? "ok " : "BAD") \(wants) \(comment ? "comment" : "chat   ") “\(text)” → \(state) · “\(t?["status"]?.string ?? "")”\(w.host.sent.isEmpty ? "" : " · asked a chat")", right, w.inbox.costs.total(from: 0).usd - before)
    }
}
