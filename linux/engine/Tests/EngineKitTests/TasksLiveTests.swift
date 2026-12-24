import Foundation
import Testing
@testable import EngineKit

/// The live check (docs/tasks.md): the real model on an invented chat, never a real one, turn by turn and again from its
/// history; prints both lists as the dry run does. Off unless `TASKS_LIVE=1`; about two cents:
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

    /// Short chats, each about one thing that went wrong on a real one, with the list it should end with.
    static let situations: [(name: String, expected: String, turns: [@MainActor (TaskWorld) -> Void])] = [
        ("finished or handed off, then another request", "all four done (search on the site, footer, green button; search in the app once its chat answers), nothing ever parked", [
            { $0.turn("loja", "cria uma busca por nome na página de pedidos", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/41\n")], "A busca está pronta no PR #41. Posso fazer o merge?") },
            { $0.turn("loja", "pode", steps: [("gh pr merge 41 --squash", "Merged")], "Merge do PR #41 feito. A busca sai na próxima versão.") },
            { $0.turn("loja", "pede pro chat do app colocar a mesma busca lá", steps: [(#"orca orchestration send --to orca_session_id:app --subject "Busca por nome no app""#, "Sent msg_p1")], "Passei o pedido para o chat do app. Ele me avisa quando terminar.") },
            { $0.turn("loja", "agora arruma o rodapé, que está torto no celular", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/42\n"), ("gh pr merge 42 --squash", "Merged")], "O rodapé está certo no celular, PR #42 já com merge. Entra na próxima versão.") },
            { $0.turn("loja", "deixa o botão de comprar verde", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/43\n"), ("gh pr merge 43 --squash", "Merged")], "Botão verde, PR #43 com merge.") },
            { $0.turn("loja", "publica a versão nova", steps: [("gh release create v1.8.0 --generate-notes", "https://github.com/acme/shop/releases/tag/v1.8.0\n")], "A v1.8.0 está no ar, com a busca por nome, o rodapé e o botão verde.") },
            { $0.turn("loja", mail: TaskWorld.mail(from: "app", type: "status", id: "msg_p2", "Busca no app pronta", body: "A busca por nome está no app e já foi publicada."), "O chat do app terminou: a busca por nome já está publicada lá também.") },
        ]),
        ("a plan in phases", "parked: the payment system, 3 steps, the first done with PR #51. done: the welcome e-mail", [
            { $0.turn("loja", "escreve um plano pra trocar o sistema de pagamento da loja, sem mexer em nada ainda", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/50\n"), ("gh pr merge 50 --squash", "Merged")], "O plano está escrito em docs/pagamento.md (PR #50, com merge).\n\n**Fase 1:** isolar o código de pagamento atual atrás de uma interface.\n**Fase 2:** ligar o provedor novo, só para pedidos de teste.\n**Fase 3:** migrar todos os clientes e desligar o antigo.\n\nCada fase é um PR e a loja continua no ar o tempo todo.") },
            { $0.turn("loja", "quanto custa o provedor novo por mês?", "Uns R$ 200 fixos mais 0,9% por venda. Hoje a loja paga 1,8%, então ele se paga a partir de uns 25 mil de vendas.") },
            { $0.turn("loja", "gostei, começa pela fase 1", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/51\n")], "A interface está pronta no PR #51, com os testes passando. Posso fazer o merge?") },
            { $0.turn("loja", "pode", steps: [("gh pr merge 51 --squash", "Merged")], "Merge feito. Nada mudou para o cliente. O próximo passo é o provedor novo. Começo?") },
            { $0.turn("loja", "por enquanto não quero seguir com isso", "Certo, paro aqui.") },
            { $0.turn("loja", "vê por que o e-mail de boas-vindas não chega", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/52\n"), ("gh pr merge 52 --squash", "Merged")], "O remetente estava errado. Corrigi, fiz o merge do PR #52 e o e-mail de boas-vindas já chega.") },
        ]),
        ("one deliverable, two names", "one open task: the sales dashboard, waiting on him to authorize production. done: the slow test", [
            { $0.turn("loja", "quero um painel de vendas pro time comercial", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/61\n"), ("gh pr merge 61 --squash", "Merged")], "O painel de vendas está pronto (PR #61, com merge) e no ambiente de testes. Para ir para produção falta aplicar as migrações 12 e 13 e publicar. Isso só faço com a sua autorização: posso publicar em produção?") },
            { $0.turn("loja", "antes disso, os testes estão demorando demais, dá um jeito", steps: [("gh pr create --fill", "https://github.com/acme/shop/pull/62\n"), ("gh pr merge 62 --squash", "Merged")], "Os testes caíram de 9 para 2 minutos (PR #62, com merge).") },
            { $0.turn("loja", "e as migrações 12 e 13, já testou numa cópia do banco de produção? testa e me fala", "Testei: as migrações 12 e 13 rodam em 4 segundos na cópia, sem travar nada. Falta a sua autorização para aplicar as duas em produção e publicar a versão.") },
            { $0.turn("loja", "vou olhar com calma e te falo", "Combinado. Quando você autorizar, aplico as migrações e publico.") },
        ]),
        ("postponed by himself", "parked: ask the bank for the Pix key (his words). done: Instagram link, menu letters. Never: the new font", [
            { $0.turn("loja", "arruma o link do instagram no rodapé", "Arrumado e no ar.\n\nPara o Pix funcionar em produção falta a chave do banco. Só você consegue pedir, entrando no site do banco com a sua conta. Leva uns 20 minutos. Quer fazer isso agora?") },
            { $0.turn("loja", "tenho que arrumar um tempo pra isso. aumenta a letra do menu, que está pequena", "Aumentei a letra do menu, já está no ar. Se quiser, também posso trocar a fonte da loja por uma mais moderna.") },
            { $0.turn("loja", "não, a fonte está boa assim", "Certo, a fonte fica como está.") },
        ]),
    ]

    @Test(.enabled(if: on)) func aRealModelKeepsTheInventedChatsList() async { await run(Self.expected, Self.turns) }

    @Test(.enabled(if: on)) func aRealModelInTheSituationsThatWentWrong() async {
        await withTaskGroup(of: Void.self) { g in
            for n in Self.situations.indices {
                g.addTask { @MainActor in
                    let s = Self.situations[n]
                    await self.run("\n######## \(s.name)\nExpected: \(s.expected)", s.turns)
                }
            }
        }
    }

    func run(_ expected: String, _ turns: [@MainActor (TaskWorld) -> Void]) async {
        let reader = ClaudeTaskReader(key: Self.key)
        @MainActor func world(on: Bool) async -> TaskWorld {
            let w = await TaskWorld(on: on, reader: reader)
            w.board["infra"] = ("Infra", w.now); w.board["tradutor"] = ("Loja em espanhol", w.now); w.board["app"] = ("App da loja", w.now)
            return w
        }
        // Both at once: turn by turn, and the same chat from its history.
        async let live = { @MainActor in
            let w = await world(on: true)
            w.tasks.setModel(Self.model)
            await w.read()
            for t in turns { t(w); for _ in 0..<30 where w.tasks.chats["loja"]?.seen != w.now { await w.read() } }
            let c = w.inbox.costs.total(from: 0)
            return w.tasks.markdown(title: "turn by turn", read: "\(turns.count) turns", cost: "\(c.calls) calls, US$\(String(format: "%.4f", c.usd))")
        }()
        async let history = { @MainActor in
            let w = await world(on: false)
            for t in turns { t(w) }
            await w.read()
            return await Tasks.dryRun(w.engine, chat: "loja", reader: reader, model: Self.model) ?? "not read"
        }()
        let (a, b) = await (live, history)
        print(expected, "\n", a, "\n\n", b)
        #expect(a.contains("## ") && b.contains("## "))
    }
}
