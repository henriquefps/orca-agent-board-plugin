import Foundation
import Testing
@testable import EngineKit

/// The live check (docs/inbox.md): real brief and plan calls on an invented throwaway conversation, never a real chat.
/// Off unless `INBOX_LIVE=1`; costs a fraction of a cent: `INBOX_LIVE=1 skv run anthropic -- swift test --filter InboxLive`.
@Suite struct InboxLiveTests {
    static let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] ?? ""
    static let on = ProcessInfo.processInfo.environment["INBOX_LIVE"] == "1" && !key.isEmpty

    static let transcript = [
        InboxLine(agent: false, text: "Quero um botão de exportar CSV na tela de pedidos do app de teste."),
        InboxLine(agent: true, text: "Feito: o botão exporta os pedidos filtrados, com data, cliente e total. Os testes passam."),
        InboxLine(agent: false, text: "continua"),
    ]
    static let message = "Abri o PR #12 com o botão de exportar. Antes de juntar: o CSV deve usar vírgula ou ponto e vírgula como separador? E posso fazer o merge depois disso?"

    @Test(.enabled(if: on)) func aRealBriefAndPlanWithHaikuAndABriefWithSonnet() async throws {
        let w = ClaudeWriter(key: Self.key)
        let input = InboxBriefInput(project: "throwaway", title: "Exportar CSV", transcript: Self.transcript, message: Self.message)
        for model in InboxAI.models {
            let t0 = Date()
            let a = try await w.brief(input, model: model)
            print("live brief \(model): \(String(format: "%.1f s", Date().timeIntervalSince(t0))), usage \(a.usage.map { "\($0.input)/\($0.output)" } ?? "none")")
            print("  \(a.brief)")
            #expect(!a.brief.ask.isEmpty && a.usage?.model.hasPrefix(model) == true)
        }
        let brief = try await w.brief(input, model: InboxAI.models[0]).brief
        let stale = InboxBrief(about: "Relatório semanal de um bot.", status: "Relatou 3 versões publicadas, há 3 dias.", ask: "Dizer se quer acrescentar algo.",
                               optional: true, effort: .quick, minutes: 1, stale: true)
        let t0 = Date()
        let p = try await w.plan([InboxPlanItem(id: "r1", project: "throwaway", hours: 0.2, brief: brief),
                                  InboxPlanItem(id: "r2", project: "bot", hours: 72, brief: stale)], model: InboxAI.models[0])
        print("live plan: \(String(format: "%.1f s", Date().timeIntervalSince(t0))), usage \(p.usage.map { "\($0.input)/\($0.output)" } ?? "none")")
        for e in p.order { print("  \(e.row) \(e.group.rawValue): \(e.reason)") }
        #expect(Set(p.order.map(\.row)) == ["r1", "r2"])
    }
}
