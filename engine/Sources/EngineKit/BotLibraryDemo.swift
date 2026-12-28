import AgentBoardCore
import Foundation

// `--demo`: Shelf Keeper, whose app is a page of its own (docs/bot-apps.md): the skill's example (skills/bot-app/example-page) as it is, page and
// program, over a few hundred invented books. In Portuguese its words are replaced by the table below, by whole literals.

extension Demo {
    /// Shelf Keeper's home; nil without the skill's folder or Python, and outside `--serve --demo`.
    @MainActor static var libraryHome: String?

    /// Writes the bot's home from the example and has its own program build the app.
    static func writeLibrary(_ home: String, example: String, pt: Bool = StringsFile.language().hasPrefix("pt"), now: Date = Date()) -> String? {
        do {
            try FileManager.default.createDirectory(atPath: "\(home)/app", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for (name, quote) in [("index.html", "'"), ("books.py", "'"), ("screen.json", "\"")] {
                var text = try String(contentsOfFile: "\(example)/\(name)", encoding: .utf8)
                if pt { for (en, word) in words { text = text.replacingOccurrences(of: quote + en + quote, with: quote + word + quote) } }
                if name == "screen.json" { text = text.replacingOccurrences(of: #""version": "1.0","#, with: #""version": "1.0", "change": {"title": "\#(changed(pt).title)", "why": "\#(changed(pt).why)"},"#) }
                try Data(text.utf8).write(to: URL(fileURLWithPath: "\(home)/app/\(name)"))
            }
            try library(pt, now).encoded().write(to: URL(fileURLWithPath: "\(home)/library.json"))
        } catch { log("demo: no library (\((error as NSError).code))"); return nil }
        guard Shell.run("/usr/bin/env", ["python3", "\(home)/app/books.py", "build"]).ok else { log("demo: no library (its program did not run)"); return nil }
        return home
    }

    private static func changed(_ pt: Bool) -> (title: String, why: String) {
        pt ? ("As sugestões ficam no Resumo", "O que eu sugiro agora aparece no Resumo, abaixo do livro que você está lendo, porque era de lá que você sempre abria a lista. A linha acima do app saiu, e o menu continua com a lista.")
            : ("Suggestions are in the Overview", "What I suggest now shows in the Overview, under the book you are reading, because you always opened the list from there. The line over the app is gone, and the menu still has the list.")
    }

    /// Its screen before the change, which left the suggestions to the line over the page; the owner has not answered.
    @MainActor static func writeLibraryScreens(_ home: String, kept: String) {
        guard let folder = BotAppFolder(home: home), case .success(let app) = BotApp.load(folder) else { return }
        let before = app.components.map { c in c.object.map { o in .object(o.filter { $0.key != "showsList" }) } ?? c }
        keep([.init(id: BotApp(components: before, data: .null, parts: [:], pages: app.pages).screenId, at: Engine.clock - 6 * 86_400_000, title: L("First screen"), why: "", components: before, pages: app.pages),
              .init(id: app.screenId, at: Engine.clock, title: app.title ?? "", why: app.why ?? "", components: app.components, pages: app.pages)], of: "Local|folder:bot-shelf", in: kept)
    }

    private static let words: [(String, String)] = [
        ("Library", "Biblioteca"), ("Searches every book", "Busca em todos os livros"), ("Changes the genre of a book", "Muda o gênero de um livro"), ("Changes what you wrote about a book", "Muda o que você escreveu sobre um livro"),
        ("To decide", "Para decidir"), ("No suggestion waits for you.", "Nenhuma sugestão esperando você."), ("To read", "Para ler"), ("Not for me", "Não é para mim"), ("I want to read it", "Quero ler"),
        ("Not my genre", "Não é meu gênero"), ("Too long", "Longo demais"), ("Already read it", "Já li"),
        ("This book is no longer in the library.", "Este livro não está mais na biblioteca."), ("There is no such genre.", "Esse gênero não existe."), ("Genre: ", "Gênero: "), ("Note saved", "Nota salva"),
        (" book", " livro"), (" books", " livros"), (" pages", " páginas"), (" of 5", " de 5"), (" found", " na busca"), (" latest shown", " mais recentes na tela"), ("Nothing matches. Try an author, a genre or a word of your notes.", "Nada encontrado. Tente um autor, um gênero ou uma palavra das suas notas."), ("Month", "Mês"),
        ("Changes the page you are on", "Muda a página em que você está"), ("Page you are on, of ", "Página em que você está, de "), ("Save the page", "Salvar a página"), ("Page ", "Página "), ("New · ", "Novo · "), ("Books", "Livros"), ("Pages", "Páginas"), ("Read in ", "Lidos em "), (" in the year before", " no ano anterior"),
        ("Reading now", "Lendo agora"), ("Finished lately", "Terminados há pouco"), ("Searching…", "Buscando…"), ("Opening…", "Abrindo…"), ("Nothing finished this month.", "Nenhum livro terminado neste mês."),
        ("Suggested for you", "Sugestões para você"), (" · Tap to undo", " · Toque para desfazer"), ("About this book", "Sobre este livro"), ("Overview", "Resumo"), ("Genres", "Gêneros"), ("Search every book", "Buscar em todos os livros"), ("Clear", "Limpar"), ("Every month", "Todos os meses"), ("Month before", "Mês anterior"), ("Month after", "Mês seguinte"),
        ("What stayed with you?", "O que ficou com você?"), ("Your note", "Sua nota"), ("Save the note", "Salvar a nota"), ("Close", "Fechar"), ("Finished on", "Terminado em"), ("Genre", "Gênero"),
    ]

    /// About ten books a month for three years, up to today: the same ones each time.
    private static func library(_ pt: Bool, _ now: Date) -> WireValue {
        func s(_ en: String, _ word: String) -> String { pt ? word : en }
        let genres = [s("Novel", "Romance"), s("Mystery", "Mistério"), s("Science", "Ciência"), s("Poetry", "Poesia"), s("Travel", "Viagem"), s("History", "História"), s("Food", "Cozinha"), s("Short stories", "Contos")]
        let places = ["Oldmere", "Harrowgate Quay", "Grey Point", "Norwick", "Tarnbrook", "Saltmarsh", "Eastfold", "Wrenfield", "Ambervale", "Coldharbour", "Lunmoor", "Fennwick",
                      "Marrowby", "Thistledown", "Kestrel Bay", "Low Hallow", "Pinereach", "Brackenford", "Silverhythe", "Mossgate", "Dunmarrow", "Hollin Cross", "Quillhaven", "Rooksend"]
        /// By genre, in the same order: a title around a place.
        let titles: [[String]] = [
            [s("The Winter of %@", "O inverno de %@"), s("Letters from %@", "Cartas de %@"), s("The House in %@", "A casa de %@"), s("A Season in %@", "Uma estação em %@")],
            [s("The Bell of %@", "O sino de %@"), s("No One Leaves %@", "Ninguém sai de %@"), s("The %@ Ledger", "O livro-caixa de %@")],
            [s("The Tides of %@", "As marés de %@"), s("Small Machines of %@", "Pequenas máquinas de %@")], [s("Moss, %@", "Musgo, %@"), s("Songs for %@", "Canções para %@")],
            [s("On Foot to %@", "A pé até %@"), s("A Map of %@", "Um mapa de %@")], [s("The Builders of %@", "Os construtores de %@"), s("%@ Before the Railway", "%@ antes da ferrovia")],
            [s("Bread from %@", "Pães de %@"), s("The Kitchens of %@", "As cozinhas de %@")], [s("Nine Nights in %@", "Nove noites em %@"), s("Neighbours of %@", "Vizinhos de %@")]]
        let authors = ["Mara Quillon", "Tobias Fenn", "Ines Corvell", "Anselm Roe", "Petra Vale", "Ilse Tarn", "Bram Oakhollow", "Selma Wrenn", "Otis Marlowe-Finch", "Nadia Thorne", "Caspar Lindqvale", "Rosa Penhallow"]
        var state: UInt64 = 20_260_101
        func pick(_ n: Int) -> Int { state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((state >> 33) % UInt64(n)) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        func day(_ d: Date) -> String { let c = calendar.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
        let shares = [0, 0, 0, 0, 1, 1, 1, 2, 2, 3, 4, 5, 5, 6, 7, 7]
        let titleOf = genres.indices.map { g in places.flatMap { p in titles[g].map { $0.replacingOccurrences(of: "%@", with: p) } } }
        var used = genres.map { _ in 0 }, books: [WireValue] = [], back = 1
        while back < 3 * 365 {
            let g = shares[pick(shares.count)], all = titleOf[g], n = used[g]
            used[g] += 1
            guard n < all.count else { back += 1; continue }
            // A step that shares no factor with their number visits each title once.
            let title = all[(n * 7 + g) % all.count]
            books.append(.object(["id": .string("b\(books.count + 1)"), "title": .string(title), "author": .string(authors[pick(authors.count)]), "genre": .string(genres[g]), "pages": .int(Int64(g == 3 ? 70 + pick(70) : 160 + pick(380))),
                                  "rating": .int(Int64([2, 3, 3, 4, 4, 4, 5, 5][pick(8)])), "url": .string("https://books.example.com/b\(books.count + 1)"), "finished": .string(day(now.addingTimeInterval(-86_400 * Double(back)))),
                                  "note": .string(books.count % 9 == 2 ? s("The last chapter alone was worth it.", "Só o último capítulo já valeu.") : "")]))
            back += 1 + pick(6)
        }
        func idea(_ id: String, _ state: String, _ title: String, _ author: String, _ why: String) -> WireValue { .object(["id": .string(id), "state": .string(state), "title": .string(title), "author": .string(author), "why": .string(why)]) }
        return .object(["today": .string(day(now)), "status": .string(s("\(books.count) books in three years", "\(books.count) livros em três anos")), "noun": .object(["one": .string(s("suggestion", "sugestão")), "other": .string(s("suggestions", "sugestões"))]),
            "genres": .array(genres.map(WireValue.string)), "books": .array(books),
            "reading": .object(["title": .string(s("The Lake Under the Lake", "O lago sob o lago")), "author": .string("Ilse Tarn"), "genre": .string(genres[1]), "page": .int(148), "pages": .int(330)]),
            "ideas": .array([
                idea("i1", "new", s("The Glass Ferry", "A balsa de vidro"), s("Mara Quillon, 288 pages", "Mara Quillon, 288 páginas"), s("By an author you gave four stars or more five times.", "De uma autora a quem você deu quatro estrelas ou mais cinco vezes.")),
                idea("i2", "new", s("Rivers in Winter", "Rios no inverno"), s("Petra Vale, 214 pages", "Petra Vale, 214 páginas"), s("Short, and about the sea ice you noted in March.", "Curto, e sobre o gelo do mar que você anotou em março.")),
                idea("i3", "wanted", s("The Orchard Keepers", "Os guardiões do pomar"), s("Selma Wrenn, 340 pages", "Selma Wrenn, 340 páginas"), "")])])
    }
}
