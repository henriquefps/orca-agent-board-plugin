import Foundation
import Testing
@testable import EngineKit

/// The live check (docs/tasks.md): the real model on an invented chat, never a real one, turn by turn and again from its
/// history; prints both lists as the dry run does. Off unless `TASKS_LIVE=1`; about a cent:
/// `TASKS_LIVE=1 skv run anthropic -- swift test --filter TasksLive` (`TASKS_MODEL` picks another model).
@MainActor
@Suite struct TasksLiveTests {
    nonisolated static let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] ?? ""
    nonisolated static let on = ProcessInfo.processInfo.environment["TASKS_LIVE"] == "1" && !key.isEmpty
    nonisolated static let model = ProcessInfo.processInfo.environment["TASKS_MODEL"] ?? InboxAI.models[0]

    /// What each turn is there for is in its comment; the expected list is in `expected`.
    static let turns: [@MainActor (TaskWorld) -> Void] = [
        // A question, answered: no task. An offer at its end, never accepted.
        { $0.turn("loja", "por que a página de pedidos demora tanto pra abrir?", "Ela carrega todos os pedidos de uma vez, cerca de 4 mil. O banco responde rápido, o tempo vai em desenhar a tabela.\n\nSe quiser, eu posso também trocar a biblioteca de tabelas por uma mais leve.") },
        // A proposal, then "sim".
        { $0.turn("loja", "e o que você sugere?", "Paginar a lista: 50 pedidos por página, com a busca feita no servidor. Mexe em dois arquivos e não muda o visual. Posso fazer?") },
        { $0.turn("loja", "sim", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/31\n")], "A paginação está pronta e abri o PR #31. Os testes passam. Posso fazer o merge?") },
        { $0.turn("loja", "pode", steps: [("gh pr merge 31 --squash", "Merged")], "Merge feito. A página agora abre em menos de um segundo.") },
        // A plan of three steps, diverted after the first.
        { $0.turn("loja", "agora quero notas fiscais: primeiro emitir a nota quando o pedido é pago, depois mandar por e-mail pro cliente, e por fim um relatório mensal pro contador", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/32\n"), ("gh pr merge 32 --squash", "Merged")], "A primeira parte está pronta: a nota sai quando o pagamento confirma (PR #32, já com merge). Em seguida faço o envio por e-mail.") },
        { $0.turn("loja", "espera, um cliente avisou que o cupom NATAL10 não funciona. vê isso primeiro", "Achei: o cupom vence às 0h no horário de Londres, não no de São Paulo. A correção é uma linha. Quer que eu corrija e publique?") },
        { $0.turn("loja", "quero", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/33\n")], "Corrigido no PR #33, com um teste para o fuso. Falta você testar o cupom no ambiente de testes com a sua conta e me dizer se posso publicar.") },
        // Two unrelated requests in one message; a "not now" for one of them.
        { $0.turn("loja", "testei, funciona, publica. e mais duas coisas: troca o logo do rodapé pelo novo e vê quanto custaria aceitar Pix parcelado", steps: [("gh pr merge 33 --squash", "Merged")], "Cupom publicado.\n\nO logo do rodapé está trocado e no ar.\n\nPix parcelado: a operadora cobra 1,2% a mais por parcela e a integração leva um dia. Quer que eu comece?") },
        { $0.turn("loja", "não quero seguir com o pix agora, deixa pra depois do natal", "Combinado, o Pix parcelado fica para depois do Natal.") },
        // Work for another chat, which reports back; an approval that comes second-hand.
        { $0.turn("loja", "pede pra um worker traduzir a loja pro espanhol", steps: [("orca orchestration worker-start --spec x --task-title 'Loja em espanhol'", #"{"dispatchId":"ctx_e5","runId":"run_1"}"#)], "Um worker está traduzindo a loja para o espanhol. Aviso quando ele terminar.") },
        { $0.turn("loja", mail: TaskWorld.mail(from: "tradutor", type: "worker_done", id: "msg_e5", "Tradução pronta", body: "Traduzi as 212 frases. O PR #34 está aberto, com as telas em anexo.\n{\"dispatchId\":\"ctx_e5\"}"), "O worker terminou a tradução: 212 frases, PR #34 aberto. Revise as telas em espanhol e diga se posso fazer o merge.") },
        // Work for another chat that never comes back.
        { $0.turn("loja", "pergunta pro chat de infra se dá pra dobrar a memória do servidor antes da black friday, e dobra se ele deixar", steps: [(#"orca orchestration send --to orca_session_id:infra --type question --subject "Dobrar a memória?""#, "Sent msg_i1")], "Perguntei ao chat de infra. Quando ele responder eu sigo.") },
        // An agent's own small talk and thanks: nothing.
        { $0.turn("loja", "valeu", "Por nada. Continuo esperando a infra.") },
    ]

    static let expected = """
        Expected: done: paginate orders; coupon NATAL10; footer logo. parked: invoices (1 of 3 steps), Pix in installments.
        you: Spanish shop (review PR #34; its worker answered). doing: server memory (waiting on infra). Never: the lighter table library; the slow page question alone.
        """

    @Test(.enabled(if: on)) func aRealModelKeepsTheInventedChatsList() async throws {
        let reader = ClaudeTaskReader(key: Self.key)
        // Both at once: turn by turn, and the same chat from its history.
        async let live = { @MainActor in
            let w = await TaskWorld(reader: reader)
            w.tasks.setModel(Self.model)
            w.board["infra"] = ("Infra", w.now); w.board["tradutor"] = ("Loja em espanhol", w.now)
            await w.read()
            for t in Self.turns { t(w); for _ in 0..<30 where w.tasks.chats["loja"]?.seen != w.now { await w.read() } }
            let c = w.inbox.costs.total(from: 0)
            return w.tasks.markdown(title: "turn by turn", read: "\(Self.turns.count) turns", cost: "\(c.calls) calls, US$\(String(format: "%.4f", c.usd))")
        }()
        async let history = { @MainActor in
            let w = await TaskWorld(on: false)
            w.board["infra"] = ("Infra", w.now); w.board["tradutor"] = ("Loja em espanhol", w.now)
            for t in Self.turns { t(w) }
            await w.read()
            return await Tasks.dryRun(w.engine, chat: "loja", reader: reader, model: Self.model) ?? "not read"
        }()
        let (a, b) = await (live, history)
        print(Self.expected, "\n", a, "\n\n", b)
        #expect(a.contains("## ") && b.contains("## "))
    }
}
