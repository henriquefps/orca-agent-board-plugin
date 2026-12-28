import AgentBoardCore
import Foundation

// `--demo`: the app of the demo's Flat Scout (docs/bot-apps.md), with invented flats for rent, as the bot itself would write it:
// its files in a temporary folder that the engine reads like any other bot's; and a small one of a bot whose computer is away. `⟦English¦Português⟧` is the text in the
// engine's language.

extension Demo {
    /// Flat Scout's home; nil outside `--serve --demo`, where nothing reads it.
    @MainActor static var appHome: String?

    /// Plant Sitter, on Build server.
    static let awayBot = "Build server|folder:bot-plants"

    /// Its app as the engine kept it before that computer went away.
    @MainActor static func keepAwayApp(_ home: String, kept: String) {
        guard writeApp(home, [(BotAppFolder.screen, awayScreen), (BotAppFolder.data, awayData)]) != nil, let folder = BotAppFolder(home: home), case .success(let app) = BotApp.load(folder) else { return }
        _ = PushSubscriberFile.write(BotApps.good(app), to: BotApps.file(kept, awayBot, "good"))
    }

    /// Writes the app's folder and returns the bot's home.
    static func writeApp(_ home: String, _ files: [(String, String)] = [(BotAppFolder.screen, appScreen), (BotAppFolder.data, appData), ("metres.html", appPage)],
                         pt: Bool = StringsFile.language().hasPrefix("pt")) -> String? {
        do {
            try FileManager.default.createDirectory(atPath: "\(home)/app", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for (name, text) in files {
                try Data(text.replacingOccurrences(of: "⟦([^¦⟧]*)¦([^⟧]*)⟧", with: pt ? "$2" : "$1", options: .regularExpression).utf8).write(to: URL(fileURLWithPath: "\(home)/app/\(name)"))
            }
            return home
        } catch { log("demo: no bot app (\(error))"); return nil }
    }

    /// Its screen as it was before: two earlier ones, and the latest not answered yet.
    @MainActor static func writeScreens(_ home: String, kept: String, pt: Bool = StringsFile.language().hasPrefix("pt")) {
        guard let folder = BotAppFolder(home: home), case .success(let app) = BotApp.load(folder) else { return }
        func without(_ gone: Set<String>, _ all: [WireValue]) -> [WireValue] {
            all.filter { !gone.contains($0["id"]?.string ?? "") }.map { c in
                guard var o = c.object else { return c }
                for k in ["children", "filters", "buttons"] { if let a = o[k]?.array { o[k] = .array(a.filter { !gone.contains($0.string ?? $0["id"]?.string ?? $0["to"]?.string ?? "") }) } }
                return .object(o)
            }
        }
        func screen(_ days: Int64, _ title: String, _ why: String, _ components: [WireValue], _ pages: [String: String] = [:]) -> BotApps.Screen {
            let id = BotApp(components: components, data: .null, parts: [:], pages: pages).screenId
            return BotApps.Screen(id: id, at: Engine.clock - days * 86_400_000, title: title, why: why, components: components, pages: pages)
        }
        let second = without(["metres"], app.components)
        let all = [screen(9, L("First screen"), "", without(["catch", "later"], second)),
                   screen(4, pt ? "Marca o porém de cada imóvel" : "Marks the catch of each flat", pt ? "Você perguntou pelo elevador e pelo barulho em três imóveis." : "You asked about the lift and the noise of three flats.", second),
                   screen(0, app.title ?? "", app.why ?? "", app.components, app.pages)]
        keep(all, of: "Local|folder:bot-scout", in: kept)
    }

    /// The screens of a bot as the engine kept them, oldest first, the last one not answered yet.
    @MainActor static func keep(_ all: [BotApps.Screen], of bot: String, in kept: String) {
        var saved = BotApps.Saved()
        saved.latest = all.last?.id
        saved.back = all.dropLast().last?.id
        for (kind, d) in [("screens", try? Wire.encoder.encode(all)), ("state", try? Wire.encoder.encode(saved))] { if let d { _ = PushSubscriberFile.write(d, to: BotApps.file(kept, bot, kind)) } }
    }

    static let awayScreen = #"""
    {"version": "1.0", "createSurface": {"surfaceId": "main", "catalogId": "https://github.com/henriquefps/orca-agent-board-plugin/bot-apps/v1", "components": [
      {"id": "root", "component": "Column", "children": ["plants"]},
      {"id": "plants", "component": "List", "children": {"path": "/items", "componentId": "plant"}, "filters": [
        {"id": "dry", "label": "⟦Dry¦Secas⟧", "states": ["dry"], "decide": true, "empty": "⟦No plant needs you.¦Nenhuma planta precisa de você.⟧"},
        {"id": "fine", "label": "⟦Fine¦Bem⟧", "states": ["fine", "watering"]}]},
      {"id": "plant", "component": "Card", "children": ["name", "line", "water"]},
      {"id": "name", "component": "Text", "variant": "title", "text": {"@path": "title"}},
      {"id": "line", "component": "Text", "text": {"@path": "line"}},
      {"id": "water", "component": "Actions", "states": ["dry"], "buttons": [
        {"label": "⟦Not today¦Hoje não⟧", "icon": "x", "tone": "quiet", "to": "fine", "action": {"event": {"name": "skip"}}},
        {"label": "⟦Water it¦Regar⟧", "variant": "primary", "icon": "check", "tone": "good", "to": "watering", "action": {"event": {"name": "water"}}}]}
    ]}}
    """#

    static let awayData = #"""
    {"status": "⟦Measured at 8:00¦Mediu às 8h⟧", "noun": {"one": "⟦plant¦planta⟧", "other": "⟦plants¦plantas⟧"}, "items": [
      {"id": "basil", "state": "dry", "title": "⟦Basil¦Manjericão⟧", "line": "⟦Kitchen window. Dry since yesterday.¦Janela da cozinha. Seco desde ontem.⟧"},
      {"id": "fern", "state": "dry", "title": "⟦Fern¦Samambaia⟧", "line": "⟦Hallway. Dry since this morning.¦Corredor. Seca desde hoje cedo.⟧"},
      {"id": "cactus", "state": "fine", "title": "⟦Cactus¦Cacto⟧", "line": "⟦Next water in two weeks.¦Próxima rega em duas semanas.⟧"}]}
    """#

    static let appScreen = #"""
    {"version": "1.0", "change": {"title": "⟦Compares the price of a square metre¦Compara o preço do metro quadrado⟧", "why": "⟦The new flats now start with what a square metre costs in each, because you declined two for being too small for the rent.¦Os novos agora começam pelo preço do metro quadrado de cada um, porque você recusou dois por serem pequenos demais para o aluguel.⟧"},
     "createSurface": {"surfaceId": "main", "catalogId": "https://github.com/henriquefps/orca-agent-board-plugin/bot-apps/v1", "components": [
      {"id": "root", "component": "Column", "children": ["review", "note", "question", "metres", "flats", "rules"]},
      {"id": "review", "component": "Message", "value": {"@path": "/review"}},
      {"id": "note", "component": "Message", "title": "⟦A note from Flat Scout¦Recado do Flat Scout⟧", "value": {"@path": "/note"}},
      {"id": "question", "component": "Message", "title": "⟦Flat Scout asks¦Flat Scout pergunta⟧", "value": {"@path": "/question"}, "answers": [
        {"label": "⟦Yes¦Pode⟧", "variant": "primary", "icon": "check", "tone": "good", "action": {"event": {"name": "accept_rule"}}},
        {"label": "⟦No¦Não⟧", "icon": "x", "tone": "bad", "action": {"event": {"name": "refuse_rule"}}}]},
      {"id": "metres", "component": "Custom", "title": "⟦What a square metre costs a month¦Quanto custa o metro quadrado por mês⟧", "page": "metres.html", "data": {"metres": {"@path": "/metres"}}, "actions": "decide"},
      {"id": "flats", "component": "List", "children": {"path": "/items", "componentId": "row"}, "filters": [
        {"id": "new", "label": "⟦New¦Novos⟧", "states": ["new"], "decide": true, "componentId": "flat", "empty": "⟦No flat waits for you. The next search is tomorrow at 9.¦Nenhum apartamento esperando você. A próxima busca é amanhã às 9h.⟧"},
        {"id": "going", "label": "⟦In progress¦Em andamento⟧", "states": ["review", "preparing", "sent"], "mark": ["review"], "componentId": "going"},
        {"id": "later", "label": "⟦Later¦Depois⟧", "states": ["later"]},
        {"id": "declined", "label": "⟦Declined¦Recusados⟧", "states": ["declined"]}]},

      {"id": "flat", "component": "Card", "detail": "flat_detail", "children": ["title", "agency", "place", "rent", "fit", "catch", "decide"]},
      {"id": "title", "component": "Text", "variant": "title", "text": {"@path": "title"}},
      {"id": "agency", "component": "Text", "variant": "caption", "text": {"@path": "agency"}},
      {"id": "place", "component": "Text", "text": {"@path": "place"}},
      {"id": "rent", "component": "Text", "variant": "strong", "text": {"@path": "rent"}, "detail": {"@path": "lease"}, "empty": "⟦Rent not stated¦Aluguel não informado⟧"},
      {"id": "fit", "component": "Text", "text": {"@path": "fit"}},
      {"id": "catch", "component": "Text", "icon": "warning-circle", "tone": "attention", "text": {"@path": "catch"}},
      {"id": "decide", "component": "Actions", "buttons": [
        {"label": "⟦Decline¦Não quero⟧", "icon": "x", "tone": "bad", "to": "declined", "reasons": ["⟦Rent¦Aluguel⟧", "⟦Noise¦Barulho⟧", "⟦Too far from the centre¦Longe demais do centro⟧", "⟦No lift¦Sem elevador⟧", "⟦Too small¦Pequeno demais⟧", "⟦Old ad¦Anúncio antigo⟧"], "action": {"event": {"name": "decline"}}},
        {"label": "⟦Later¦Depois⟧", "variant": "small", "icon": "clock", "tone": "quiet", "to": "later", "action": {"event": {"name": "later"}}},
        {"label": "⟦I want it¦Quero⟧", "variant": "primary", "icon": "check", "tone": "good", "to": "preparing", "done": "⟦It writes to the agency, you check before it goes out.¦Ele escreve para a imobiliária, você confere antes de enviar.⟧", "action": {"event": {"name": "want", "context": {"link": {"@path": "url"}}}}}]},

      {"id": "flat_detail", "component": "Detail", "title": {"@path": "title"}, "subtitle": {"@path": "agency"}, "facts": [
        {"label": "⟦Where¦Onde⟧", "value": {"@path": "place"}}, {"label": "⟦Lease¦Contrato⟧", "value": {"@path": "lease"}}, {"label": "⟦Rent¦Aluguel⟧", "value": {"@path": "rent"}}],
        "children": ["catch", "about", "why", "missing", "open"], "actions": "decide"},
      {"id": "about", "component": "Text", "label": "⟦The flat¦O apartamento⟧", "text": {"@path": "about"}},
      {"id": "why", "component": "Text", "label": "⟦Why it fits¦Por que combina⟧", "text": {"@path": "fit"}},
      {"id": "missing", "component": "Text", "label": "⟦What is missing¦O que falta⟧", "text": {"@path": "missing"}},
      {"id": "open", "component": "Actions", "buttons": [{"label": "⟦Open the ad¦Abrir o anúncio⟧", "variant": "small", "action": {"functionCall": {"@call": "openUrl", "args": {"url": {"@path": "url"}}}}}]},

      {"id": "going", "component": "Card", "children": ["title", "agency", "is_review", "is_preparing", "is_sent", "check_it", "give_up"]},
      {"id": "is_review", "component": "Text", "states": ["review"], "icon": "hand-palm", "tone": "attention", "text": "⟦Ready for your OK¦Pronto para o seu ok⟧"},
      {"id": "is_preparing", "component": "Text", "states": ["preparing"], "icon": "circle-notch", "tone": "progress", "text": "⟦Writing to the agency¦Escrevendo para a imobiliária⟧"},
      {"id": "is_sent", "component": "Text", "states": ["sent"], "icon": "check", "tone": "good", "text": {"@path": "line"}},
      {"id": "check_it", "component": "Actions", "states": ["review"], "buttons": [{"label": "⟦Review in the chat¦Revisar no chat⟧", "variant": "primary", "action": {"functionCall": {"@call": "openChat"}}}]},
      {"id": "give_up", "component": "Actions", "states": ["preparing"], "buttons": [{"label": "⟦Give up¦Desistir⟧", "variant": "small", "icon": "x", "tone": "bad", "to": "declined", "action": {"event": {"name": "give_up"}}}]},

      {"id": "row", "component": "Card", "variant": "row", "children": ["title", "line", "again"]},
      {"id": "line", "component": "Text", "variant": "caption", "text": {"@path": "line"}},
      {"id": "again", "component": "Actions", "buttons": [{"label": "⟦Look again¦Rever⟧", "variant": "quiet", "icon": "eye", "to": "new", "action": {"event": {"name": "look_again"}}}]},

      {"id": "rules", "component": "EditableList", "icon": "lightbulb", "title": "⟦What I learned¦O que aprendi⟧", "text": {"@path": "/rulesLine"}, "value": {"@path": "/rules"},
        "description": "⟦I use these rules in every search. Correct what is wrong.¦Uso estas regras em toda busca. Corrija o que estiver errado.⟧", "add": "⟦Add a rule¦Acrescentar uma regra⟧"}
    ]}}
    """#

    static let appData = #"""
    {"status": "⟦Searched today, 9:12¦Buscou hoje, 9h12⟧", "noun": {"one": "⟦flat¦imóvel⟧", "other": "⟦flats¦imóveis⟧"},
     "review": {"id": "r-fern", "icon": "hand-palm", "tone": "attention", "title": "⟦The visit to Fern Court is ready¦Visita ao Fern Court pronta⟧", "text": "⟦I only ask for it with your OK¦Só peço com o seu ok⟧", "open": {"filter": "going"}},
     "note": {"id": "m-1", "text": "⟦Four new flats. Alder Row is the best match. The other three have a catch, marked on the card.¦Quatro apartamentos novos. O de Alder Row é o que mais combina. Os outros três têm um porém, marcado no card.⟧"},
     "question": {"id": "q-lift", "text": "⟦May I skip flats above the second floor without a lift?¦Posso evitar apartamentos sem elevador acima do segundo andar?⟧"},
     "notification": {"id": "n-1", "title": "⟦Flat Scout: 4 new flats¦Flat Scout: 4 apartamentos novos⟧", "body": "⟦Two have a balcony, and three state the rent.¦Dois têm varanda, e três informam o aluguel.⟧", "open": {"item": "alder"}},
     "items": [
      {"id": "alder", "state": "new", "title": "⟦Two bedrooms¦Dois quartos⟧, Alder Row", "agency": "Bluegate Homes, ⟦posted 2 days ago¦publicado há 2 dias⟧", "place": "⟦Second floor, with a lift¦Segundo andar, com elevador⟧", "lease": "⟦12 months¦12 meses⟧", "rent": "⟦€ 1,150 a month¦€ 1.150 por mês⟧", "url": "https://flats.example.com/alder",
       "fit": "⟦A balcony and a quiet street, the two things you asked for.¦Varanda e rua tranquila, as duas coisas que você pediu.⟧", "missing": "⟦Nothing important.¦Nada importante.⟧", "about": "⟦68 square metres, facing a small park. The kitchen is new and the building has a bicycle room.¦68 metros quadrados, de frente para uma pracinha. A cozinha é nova e o prédio tem bicicletário.⟧"},
      {"id": "lantern", "state": "new", "title": "⟦Loft with a high ceiling¦Loft de pé-direito alto⟧, Lantern Street", "agency": "Corner & Key, ⟦posted 5 days ago¦publicado há 5 dias⟧", "place": "⟦Fourth floor¦Quarto andar⟧", "lease": "⟦24 months¦24 meses⟧", "rent": "⟦€ 980 a month¦€ 980 por mês⟧", "url": "https://flats.example.com/lantern",
       "fit": "⟦Plenty of light and a balcony, ten minutes on foot from the station.¦Bastante luz e varanda, a dez minutos a pé da estação.⟧", "missing": "⟦A lift. You asked for one.¦Elevador. Você pediu um.⟧", "catch": "⟦Fourth floor without a lift¦Quarto andar sem elevador⟧", "about": "⟦One open room of 55 square metres, with the bedroom on a gallery.¦Um ambiente aberto de 55 metros quadrados, com o quarto no mezanino.⟧"},
      {"id": "quarry", "state": "new", "title": "⟦Garden flat¦Apartamento com jardim⟧, Quarry Lane", "agency": "Bluegate Homes, ⟦posted yesterday¦publicado ontem⟧", "place": "⟦Ground floor¦Térreo⟧", "lease": "⟦12 months, renewable¦12 meses, renovável⟧", "url": "https://flats.example.com/quarry",
       "fit": "⟦A garden of its own and room for a desk.¦Jardim próprio e espaço para uma mesa de trabalho.⟧", "missing": "⟦The rent. I can ask the agency.¦O aluguel. Posso perguntar à imobiliária.⟧", "catch": "⟦Free only from March¦Livre só a partir de março⟧", "about": "⟦60 square metres in a house with three flats. The owner lives on the first floor and keeps the garden with the tenants. Heating is included, water is not. The windows were changed last year, and the bathroom has a bath and no shower screen. Pets are welcome. The agency shows it on Tuesdays and Thursdays, after 5.¦60 metros quadrados em uma casa com três apartamentos. A dona mora no primeiro andar e cuida do jardim com os inquilinos. O aquecimento está incluído, a água não. As janelas foram trocadas no ano passado, e o banheiro tem banheira, sem box. Aceita animais. A imobiliária mostra às terças e quintas, depois das 17h.⟧"},
      {"id": "mill", "state": "new", "title": "⟦Studio¦Estúdio⟧, Old Mill Yard", "agency": "Maple Lettings, ⟦posted 4 months ago¦publicado há 4 meses⟧", "place": "⟦First floor, with a lift¦Primeiro andar, com elevador⟧", "lease": "⟦6 months¦6 meses⟧", "rent": "⟦€ 720 a month¦€ 720 por mês⟧", "url": "https://flats.example.com/mill",
       "fit": "⟦Furnished, and the cheapest of the four.¦Mobiliado, e o mais barato dos quatro.⟧", "missing": "⟦Space: 31 square metres.¦Espaço: 31 metros quadrados.⟧", "catch": "⟦A four-month-old ad, still open¦Anúncio de quatro meses, ainda aberto⟧", "about": "⟦One room with a small kitchen, in a former mill by the canal.¦Um ambiente com cozinha pequena, em um antigo moinho junto ao canal.⟧"},
      {"id": "fern", "state": "review", "title": "⟦One bedroom¦Um quarto⟧, Fern Court", "agency": "Corner & Key"},
      {"id": "orchard", "state": "preparing", "title": "⟦Two bedrooms¦Dois quartos⟧, Orchard Walk", "agency": "Maple Lettings"},
      {"id": "harbour", "state": "sent", "title": "⟦Top floor¦Cobertura⟧, Heron Quay", "agency": "Bluegate Homes", "line": "⟦Visit asked for 3 days ago¦Visita pedida há 3 dias⟧"},
      {"id": "willow", "state": "later", "title": "⟦Two bedrooms¦Dois quartos⟧, Willow Bend", "line": "⟦Maple Lettings. Kept 3 days ago¦Maple Lettings. Guardado há 3 dias⟧"},
      {"id": "tunnel", "state": "declined", "title": "⟦Studio¦Estúdio⟧, Tunnel Road", "line": "⟦Corner & Key. On a noisy road¦Corner & Key. Em rua barulhenta⟧"},
      {"id": "kiln", "state": "declined", "title": "⟦One bedroom¦Um quarto⟧, Kiln Street", "line": "⟦Bluegate Homes. Too small¦Bluegate Homes. Pequeno demais⟧"}],
     "metres": {"note": "⟦Quarry Lane does not state the rent. Tap a flat to decide.¦Quarry Lane não informa o aluguel. Toque em um imóvel para decidir.⟧", "flats": [
      {"item": "alder", "name": "Alder Row", "size": "68 m²", "cost": 16.9, "text": "€ 17"}, {"item": "lantern", "name": "Lantern Street", "size": "55 m²", "cost": 17.8, "text": "€ 18"}, {"item": "mill", "name": "Old Mill Yard", "size": "31 m²", "cost": 23.2, "text": "€ 23"}]},
     "rulesLine": "⟦3 rules from what you declined¦3 regras tiradas das suas recusas⟧",
     "rules": [
      {"id": "kitchen", "text": "⟦Nothing with a shared kitchen.¦Nada com cozinha compartilhada.⟧", "note": "⟦From 3 declined flats¦De 3 recusas⟧"},
      {"id": "noise", "text": "⟦Nothing on a main road.¦Nada em avenida movimentada.⟧", "note": "⟦From 2 declined flats¦De 2 recusas⟧"},
      {"id": "old", "text": "⟦An ad older than three months only when it is still open.¦Anúncio com mais de três meses, só se ainda estiver aberto.⟧", "note": "⟦From 1 declined flat¦De 1 recusa⟧"}]}
    """#

    /// The Custom block: a bar per flat, each a button that asks the app about it.
    static let appPage = #"""
    <style>
      ol { list-style: none; margin: 0; padding: 0 } p { margin: 4px 0 0; font-size: 13px; color: var(--muted-foreground) }
      button { display: grid; grid-template-columns: 1fr auto; gap: 6px 12px; align-content: center; width: 100%; min-height: 52px; padding: 0; border: 0; background: none; text-align: left }
      small { font-size: 13px; color: var(--muted-foreground); margin-left: 8px; white-space: nowrap } b { font-weight: 500 } i { grid-column: 1 / -1; height: 8px; border-radius: 0 4px 4px 0; background: var(--series-1) }
    </style>
    <ol></ol><p></p>
    <script>
      const make = (tag, text = '') => Object.assign(document.createElement(tag), { textContent: text })
      orca.onData(({ metres }) => {
        const most = Math.max(...metres.flats.map((f) => f.cost))
        document.querySelector('ol').replaceChildren(...metres.flats.map((f) => {
          const row = make('li'), tap = make('button'), name = make('span'), bar = make('i')
          name.append(make('b', f.name), make('small', f.size))
          bar.style.width = `${100 * f.cost / most}%`
          tap.append(name, make('b', f.text), bar)
          tap.addEventListener('click', () => orca.ask(f.item))
          row.append(tap)
          return row
        }))
        document.querySelector('p').textContent = metres.note
      })
    </script>
    """#
}
