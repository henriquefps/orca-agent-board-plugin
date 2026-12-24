import Foundation
import Testing
@testable import EngineKit

/// The live check of Jev's questions (docs/tasks.md, "When a prompt is sent"), on invented chats: prints each probability,
/// the time and the cost. Off unless `TASKS_LIVE=1`; far under a cent:
/// `TASKS_LIVE=1 skv run typesafe -- swift test --filter TasksPromptLive`.
@Suite struct TasksPromptLiveTests {
    static let key = ProcessInfo.processInfo.environment["TYPESAFE_API_KEY"] ?? ""
    static let on = ProcessInfo.processInfo.environment["TASKS_LIVE"] == "1" && !key.isEmpty

    static let tasks: [PromptInput.Item] = [
        .init(title: "Retry failed payment webhooks", expects: "Say whether PR #60 can be merged.", status: "Retries work, with tests."),
        .init(title: "Brand and price filters in search", expects: "", status: "The brand filter is in; the price one is missing."),
        .init(title: "Countdown for the promo's last day", expects: "", status: "Not started."),
    ]
    static let asksA = "The retries work and the 14 tests pass. PR #60 is open. The search filters are still half done, I left them aside for this. Shall I merge PR #60?"
    static let tarefas: [PromptInput.Item] = [
        .init(title: "Notas fiscais por e-mail", expects: "Dizer se o envio pode ir para todos os clientes.", status: ""),
        .init(title: "Trocar o logo do rodapé", expects: "", status: "Feito numa branch, falta o PR."),
    ]
    /// What each prompt is about, by the tasks' places.
    static let cases: [(name: String, input: PromptInput, about: Set<Int>)] = [
        ("a short yes to the question about task 1", .init(prompt: "yes, go ahead", before: asksA, tasks: tasks), [0]),
        ("names task 2 outright", .init(prompt: "finish the price filter in the search now", before: asksA, tasks: tasks), [1]),
        ("something new", .init(prompt: "why does the login page take 8 seconds to open on my phone?", before: asksA, tasks: tasks), []),
        ("two tasks", .init(prompt: "merge it, and then start the countdown for the promo", before: asksA, tasks: tasks), [0, 2]),
        ("sim, pode", .init(prompt: "sim, pode", before: "Testei com três clientes e a nota chegou nos três. Posso ligar o envio para todos?", tasks: tarefas), [0]),
        ("continua", .init(prompt: "continua", before: "O logo novo já está no rodapé, numa branch. Agora vou abrir o PR dele.", tasks: tarefas), [1]),
        ("algo novo", .init(prompt: "quanto custaria aceitar Pix parcelado?", before: "Testei com três clientes e a nota chegou nos três. Posso ligar o envio para todos?", tasks: tarefas), []),
    ]

    @Test(.enabled(if: on)) func jevPlacesThePrompts() async throws {
        let judge = JevPromptJudge(key: Self.key)
        for run in 1...2 {
            for c in Self.cases {
                let t = await Inbox.timed { try await judge.judge(c.input) }
                let a = try #require(t.value, "\(t.error ?? "")"), u = try #require(a.usage)
                let tied = Set(a.about.indices.filter { a.about[$0] >= Tasks.promptFrom })
                print("LIVE run \(run) | \(c.name) | \(a.about.map { String(format: "%.2f", $0) }.joined(separator: " ")) | \(tied == c.about ? "right" : "WRONG") | \(Int(t.secs * 1000)) ms | \(u.model) \(u.input) in, \(u.output) out, US$\(String(format: "%.6f", InboxPrices.usd(u) ?? -1))")
                #expect(tied == c.about, "\(c.name)")
            }
        }
    }
}
