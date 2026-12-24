import Foundation
import Testing
@testable import EngineKit

/// The live check of comments (docs/tasks.md): the real model on an invented task and five comments, each on a fresh ledger;
/// prints what it changed, whether a chat was asked and what, and the cost. The task waits on the owner's review, so a question
/// that takes the agent for the owner ("aguardando sua revisão", as Haiku once wrote) shows here: the agent is "you", the owner is
/// spoken of in the third person. Off unless `TASKS_LIVE=1`; under a cent:
/// `TASKS_LIVE=1 skv run anthropic -- swift test --filter TasksCommentLive`.
@MainActor
@Suite struct TasksCommentLiveTests {
    static let comments: [(name: String, text: String, asks: Bool)] = [
        ("correction", "não é o PR #31 que falta, esse já entrou. falta só o texto do e-mail, e quem escreve sou eu", false),
        ("done", "isso já está pronto, testei ontem e funcionou", false),
        ("where", "em que pé está isso?", true),
        ("unclear", "acho que mudou alguma coisa aqui", true),
        ("more work", "coloca também o nome do cliente no assunto do e-mail", true),
    ]

    @Test(.enabled(if: TasksLiveTests.on)) func fiveComments() async throws {
        for c in Self.comments {
            let w = await TaskWorld()
            w.model.rules = [("avisa o cliente", { l, _ in [TaskChange(task: "new", evidence: l, title: "Avisar o cliente quando o pedido sai", state: .doing)] }),
                             ("PR #31 está aberto", { l, _ in [TaskChange(task: "=Avisar o cliente quando o pedido sai", evidence: l, state: .you, expects: "Revisar o PR #31 e dizer se pode fazer o merge.",
                                                                       status: "O envio está pronto no PR #31, com testes.", links: [.init(ref: "#31")])] })]
            await w.read()
            w.turn("loja", "avisa o cliente por e-mail quando o pedido sai", "O PR #31 está aberto, com o envio e os testes. Posso fazer o merge?")
            await w.read()
            w.now += 3 * 3_600_000
            w.tasks.reader = ClaudeTaskReader(key: TasksLiveTests.key)
            w.tasks.setModel(TasksLiveTests.model)
            await w.send("tasks.comment", ["task": w.list.keys.first ?? "", "text": c.text])
            let t = w.list.values.first, said = t?["history"]?.array?.first { $0["comment"] != nil }?["comment"]
            let r = w.inbox.costs.records.last
            print("\(c.name): \(said?["outcome"]?.string ?? "none") · state \(t?["state"]?.string ?? "") · expects “\(t?["expects"]?.string ?? "")” · status “\(t?["status"]?.string ?? "")”",
                  "· asks “\(said?["ask"]?.string ?? "")” · why “\(said?["why"]?.string ?? "")” · \(r?.input ?? 0) in, \(r?.output ?? 0) out, US$\(String(format: "%.5f", r?.usd ?? 0))", separator: "\n  ")
            #expect(!TaskSteps.has(#"\b(?:sua|seu) (?:revis|aprova|ok\b|aval|retorno|resposta|merge)|\bvoc[eê] (?:revis|aprov|j[aá] (?:revis|aprov))"#, said?["ask"]?.string ?? ""), "\(c.name): the question speaks to the owner")
            #expect(said?["outcome"]?.string == (c.asks ? "asked" : "read") && w.host.sent.count == (c.asks ? 1 : 0), "\(c.name)")
        }
    }
}
