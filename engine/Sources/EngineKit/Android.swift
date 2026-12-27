import AgentBoardCore
import AgentBoardLink
import Crypto
import Foundation
import NIOHTTP1
import OrcaLink

// `--serve`: the Android app's phones (docs/phone.md, "The Android app"). The same notes as Web Push (`PushCenter` gives
// them), each encrypted for its phone (RFC 8291, as Web Push) and delivered by Firebase (FCM.swift), plus what the
// notification's buttons may do. A phone registers over Tailscale and gets a secret; every later request is signed with
// it. An action names a notification the engine sent to that phone, and runs only while the chat is still where that
// notification found it. Logs name a phone by a short hash; never tokens, secrets, titles or text.

/// A notification a phone shows, until its turn moves on: what its buttons may act on.
struct AndroidNote: Codable, Equatable, Sendable {
    /// Random: what an action names.
    var id: String
    var cardId: String
    var kind: PushKind
    /// The Inbox row and turn end it is about (else the board's card alone).
    var row: String?
    var turn: String?
    /// The card's `updatedAt` when the chat was last read for it.
    var seenAt: Int64
    /// Where the chat was: its journal, its pending prompt, else its last message.
    var spot = ChatSpot()
    /// The approval's options the buttons pick, or the question a reply answers.
    var allow: String?
    var deny: String?
    var question: String?
    var actions: [AndroidAction] = []
    /// The action taken from it: the same one again (a lost answer, sent twice) is a success, any other is refused.
    var done: AndroidAction?
}

enum AndroidAction: String, Codable, Sendable { case reply, goAhead, approve, deny }

/// Where a chat stands for a notification: the same spot later means nothing happened in between.
struct ChatSpot: Codable, Equatable, Sendable {
    var epoch: String?
    /// The pending approval or question the person would answer first, and its revision.
    var prompt: String?
    var rev: Int64?
    /// Without a prompt: the newest message's item.
    var message: String?

    init() {}
    init(_ page: ChatPage) {
        epoch = page.epoch
        if let p = Self.pending(page) { prompt = p.id; rev = p.rev } else { message = page.items.last { $0.kind == "message" && !$0.sub }?.id }
    }

    static func pending(_ page: ChatPage) -> ChatItem? { page.items.first { ($0.kind == "approval" || $0.kind == "question") && $0.resolution == "pending" } }
}

/// One registered phone.
struct AndroidDevice: Codable, Equatable, Sendable {
    var id: String
    /// Firebase's address for the app on this phone (its installation ID).
    var fid: String
    /// The phone's public key and its RFC 8291 secret, as a Web Push subscription has.
    var p256dh: String
    var auth: String
    /// Signs the phone's requests (32 bytes, base64url); the phone keeps its copy in the Android Keystore.
    var secret: String
    var prefs: PushPrefs
    var addedAt: Int64
    var notes: [AndroidNote] = []
    /// It wants the live notification, and shows one now (nil in a file from before it existed).
    var live: Bool?
    var liveShown: Bool?

    var tag: String { String(WebPushRequest.topic(id).prefix(8)) }
}

/// A chat read for a notification.
struct AndroidChat { var target: ChatTarget; var page: ChatPage }

@MainActor
public final class AndroidCenter {
    static let maxDevices = 10, maxNotes = 50
    /// How far a request's time may be from the computer's.
    static let clockSkewMs: Int64 = 5 * 60_000
    /// The largest payload whose ciphertext, in base64url, stays under FCM's 4096 bytes of data.
    static let maxPayload = 2900

    let file: String
    var sender: FCMSender?
    private(set) var devices: [AndroidDevice]
    /// Reads a card's chat (its newest page), nil when it doesn't open on the phone or didn't answer in time.
    var readChat: (_ cardId: String) async -> AndroidChat? = { _ in nil }
    /// Sends a message to a chat, as the phone's own chat does.
    var sendMessage: (_ chat: AndroidChat, _ cardId: String, _ text: String) async throws -> Void = { _, _, _ in }
    var opensChat: (_ cardId: String) -> Bool = { _ in true }
    /// An Inbox row now.
    var row: (_ key: String) -> InboxRow? = { _ in nil }
    /// Off, the notifications follow the board alone, also those an Inbox row gave.
    var inboxOn: () -> Bool = { true }
    /// Where a card's chat lives and what its picture shows: its project, a bot's name and picture (`about`).
    var about: (_ cardId: String) -> [String: Any] = { _ in [:] }
    /// The Inbox's rows in scope, and its plan while the AI analysis is on.
    var waitingRows: () -> (rows: [InboxRow], plan: InboxPlan?) = { ([], nil) }
    private var snapshot = BoardSnapshot()
    private var profiles: [BoardProfile] = []
    /// The running turns the person may have started: their prompt, and when each began (nil: not known).
    private var following = false
    private var turns: [String: (prompt: String, since: Int64?)] = [:]
    /// Each phone's live state as last sent (nil: not known), and what it may still get.
    private var liveSent: [String: AndroidLive] = [:]
    private var budgets: [String: LiveBudget] = [:]
    private var livePending = false
    /// Notifications are silenced (`PushCenter.checkSilence`): no note goes out, and the live notification goes away.
    var silenced = false { didSet { if silenced != oldValue, sender != nil, let more = flushLive() { sendLive(after: more) } } }
    /// Waits before a changed live state goes out, so changes that come together are one message (tests replace it).
    var liveDelay: (_ ms: Int64) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0) * 1_000_000) }
    var clock: () -> Int64 = { Engine.clock }
    /// Notes an action is running for.
    private var acting: Set<String> = []
    /// Sends and chat reads started and not finished (tests wait on it).
    private(set) var inFlight = 0

    init(sender: FCMSender?, file: String) {
        self.sender = sender; self.file = file
        devices = FileManager.default.contents(atPath: file).flatMap { try? JSONDecoder().decode([AndroidDevice].self, from: $0) } ?? []
    }

    private func save() {
        guard let d = try? JSONEncoder().encode(devices) else { return }
        PushSubscriberFile.write(d, to: file)
    }

    private func work(_ f: @escaping @MainActor () async -> Void) {
        inFlight += 1
        Task { @MainActor in await f(); self.inFlight -= 1 }
    }

    static func random(_ n: Int) -> String { Base64URL.encode(Data((0..<n).map { _ in UInt8.random(in: 0...255) })) }

    // MARK: Sending

    /// A new snapshot: clears the notifications whose turn moved on, then sends each phone its new notes.
    func observe(_ snap: BoardSnapshot, notes: [PushNote], profiles: [BoardProfile], inbox: [PushNote]) {
        snapshot = snap; self.profiles = profiles
        guard sender != nil, !devices.isEmpty else { return }
        followTurns()
        liveChanged()
        for d in devices { for n in d.notes where movedOn(n) { clear(d.id, n) } }
        recheckPrompts()
        var phones: [String: (note: PushNote, devices: [String])] = [:]
        for d in devices {
            for n in PushCenter.wanted(notes, inbox: inbox, by: d.prefs, profiles: profiles) {
                phones["\(n.cardId)|\(n.inbox ?? "")", default: (n, [])].devices.append(d.id)
            }
        }
        for p in phones.values { issue(p.note, to: p.devices) }
    }

    /// An Inbox row the AI analysis moved into Waiting on you.
    func notify(_ n: PushNote, profiles: [BoardProfile]) {
        guard sender != nil else { return }
        issue(n, to: devices.filter { $0.prefs.wants(n, profiles: profiles) }.map(\.id))
    }

    /// The analysis finished for a row that already waited: the notification on screen takes its brief's ask and Go
    /// ahead, without a sound.
    func update(_ n: PushNote) {
        guard sender != nil else { return }
        issue(n, to: devices.filter { $0.notes.contains { $0.cardId == n.cardId && $0.turn == n.turn && $0.done == nil } }.map(\.id), quiet: true)
    }

    /// Reads the chat once for what the buttons may do, then sends the note to each phone.
    private func issue(_ n: PushNote, to ids: [String], quiet: Bool = false) {
        guard !ids.isEmpty, !silenced else { return }
        work { [self] in
            let chat = n.kind == .needsYou && opensChat(n.cardId) ? await readChat(n.cardId) : nil
            let (note, asks, runs) = Self.note(n, chat: chat, seenAt: findAgent(id: n.cardId, in: snapshot)?.0.updatedAt ?? 0)
            guard !movedOn(note), !silenced else { return } // answered, or silenced, while the chat was read
            for id in ids {
                guard let i = devices.firstIndex(where: { $0.id == id }) else { continue }
                var mine = note
                mine.id = Self.random(16)
                var o = PushCenter.fields(n, chat: n.inbox == nil || opensChat(n.cardId))
                o["chat"] = opensChat(n.cardId) // whether a bubble may open it
                o["note"] = mine.id
                o["actions"] = mine.actions.map(\.rawValue)
                o.merge(about(n.cardId)) { $1 }
                if let asks { o["asks"] = asks }
                if quiet { o["quiet"] = true }
                if mine.allow != nil, !Self.fit(runs, in: &o) {
                    // The phone doesn't get all that would run: no Approve, and `act` refuses one.
                    mine.allow = nil
                    mine.actions.removeAll { $0 == .approve }
                    o["actions"] = mine.actions.map(\.rawValue)
                }
                devices[i].notes.removeAll { $0.cardId == n.cardId }
                devices[i].notes.append(mine)
                devices[i].notes = Array(devices[i].notes.suffix(Self.maxNotes))
                deliver(o, to: devices[i], high: n.kind == .needsYou && !quiet)
            }
            save()
        }
    }

    /// What an approval would run, as its card in the chat shows it; a call that is only a command, as that command.
    static func runs(_ code: String?) -> String? {
        guard let code, !code.isEmpty else { return nil }
        if let o = try? JSONSerialization.jsonObject(with: Data(code.utf8)) as? [String: Any], let c = o["command"] as? String, !c.isEmpty,
           Set(o.keys).isSubset(of: ["command", "description"]) { return c }
        return code
    }

    /// Whether `runs` can be read whole on the phone: Orca did not cut it (it marks a cut at the end), and no character in
    /// it hides or reorders what is shown.
    static func readsWhole(_ runs: String) -> Bool {
        !runs.hasSuffix("…") && !runs.contains("[Orca: output truncated")
            && !runs.unicodeScalars.contains { $0.properties.generalCategory == .format || $0.properties.generalCategory == .control && $0 != "\n" && $0 != "\t" }
    }

    /// Puts what an approval would run into the message `o`: whole when it fits after everything else, else its start and
    /// "…". Whether all of it is there.
    static func fit(_ runs: String?, in o: inout [String: Any]) -> Bool {
        guard let runs else { return false }
        // `deliver` adds the time.
        func size(_ s: String) -> Int { encoded(o.merging(["runs": s, "at": Engine.clock]) { $1 })?.count ?? .max }
        if readsWhole(runs), size(runs) <= maxPayload { o["runs"] = runs; return true }
        var start = Substring(runs.prefix(maxPayload))
        while start.hasSuffix("…") { start.removeLast() }
        while !start.isEmpty, size(start + "…") > maxPayload { start.removeLast(max(1, start.count / 20)) }
        o["runs"] = start + "…"
        return false
    }

    static func encoded(_ o: [String: Any]) -> Data? { try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]) }

    /// The note's buttons, from where its chat stands; what a permission request asks (its title and the agent's words for
    /// it), and what it would run.
    static func note(_ n: PushNote, chat: AndroidChat?, seenAt: Int64) -> (AndroidNote, asks: String?, runs: String?) {
        var out = AndroidNote(id: "", cardId: n.cardId, kind: n.kind, row: n.inbox, turn: n.turn, seenAt: seenAt)
        guard let chat else { return (out, nil, nil) }
        out.spot = ChatSpot(chat.page)
        let member = isGroupMember(chat.target.header.sessionRef)
        guard let p = ChatSpot.pending(chat.page) else {
            if !member && !chat.page.working { out.actions = n.goAhead ? [.reply, .goAhead] : [.reply] }
            return (out, nil, nil)
        }
        if p.kind == "approval" {
            // A plan and a sign-in are read in the chat; so is an approval of a kind this engine doesn't know.
            guard p.subject == nil, let allow = p.options?.first(where: { $0.intent == "allow_once" }),
                  let deny = p.options?.first(where: { $0.intent == "reject_once" }) else { return (out, nil, nil) }
            out.allow = allow.id; out.deny = deny.id
            out.actions = [.approve, .deny]
            return (out, pushShorten([p.title, p.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")), runs(p.code))
        }
        // One question that takes words: the reply is its answer.
        if !member, chat.target.port.supports(ChatCapability.questionAnswers), let q = p.questions, q.count == 1, q[0].freeText { out.question = q[0].id; out.actions = [.reply] }
        return (out, pushShorten(p.title ?? ""), nil)
    }

    /// Whether the turn the notification is about is over: answered anywhere, archived, a newer turn end, or a card that
    /// left its state. A machine that did not answer changes nothing.
    func movedOn(_ n: AndroidNote) -> Bool {
        if let key = n.row, inboxOn() {
            guard let r = row(key), r.archivedAt == nil, let t = r.turns.first else { return true }
            return t.id != n.turn || t.answeredAt != nil || !t.waiting
        }
        if let (a, w) = findAgent(id: n.cardId, in: snapshot) {
            // A row's note with the Inbox off: the board may name its state differently, so it stays until the card moves.
            return pushKind(a, w) != n.kind && (n.row == nil || a.updatedAt != n.seenAt)
        }
        return snapshot.workspaces.contains { n.cardId.hasPrefix("\($0.host)|") && $0.staleSince == nil }
    }

    private func clear(_ id: String, _ n: AndroidNote) {
        guard let i = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[i].notes.removeAll { $0.id == n.id }
        deliver(["clear": n.cardId], to: devices[i], high: false)
        save()
    }

    /// A card that stays "needs you" while its prompt changes (one answered, the next asked) gives no new note: when a
    /// noted card moved, its chat is read again, and a new prompt replaces the notification.
    private func recheckPrompts() {
        var cards: [String: (at: Int64, note: AndroidNote, ids: [String])] = [:]
        for i in devices.indices {
            for j in devices[i].notes.indices where devices[i].notes[j].spot.prompt != nil {
                let n = devices[i].notes[j]
                guard let a = findAgent(id: n.cardId, in: snapshot)?.0, a.updatedAt != n.seenAt else { continue }
                devices[i].notes[j].seenAt = a.updatedAt
                cards[n.cardId, default: (a.updatedAt, n, [])].ids.append(devices[i].id)
            }
        }
        for (cardId, c) in cards {
            work { [self] in
                guard let chat = await readChat(cardId), ChatSpot(chat.page) != c.note.spot, ChatSpot.pending(chat.page) != nil,
                      let (a, w) = findAgent(id: cardId, in: snapshot) else { return }
                if silenced { // the old prompt's notification goes, and the new one waits for the summary
                    for id in c.ids { if let n = devices.first(where: { $0.id == id })?.notes.first(where: { $0.cardId == cardId }) { clear(id, n) } }
                    return
                }
                var n = pushNote(a, w, .needsYou, snapshot)
                if inboxOn() { n.inbox = c.note.row; n.turn = c.note.turn }
                issue(n, to: c.ids)
            }
        }
    }

    // MARK: The live notification

    /// When each running turn began, from its chat (else when it was first seen running): only turns the person may have
    /// started, so no worker's and none that another agent's mail opened. A turn that already ran when the engine began to look has no start but its chat's.
    private func followTurns() {
        guard devices.contains(where: { $0.live == true }) else { following = false; return turns.removeAll() }
        let first = !following
        following = true
        for w in snapshot.workspaces where w.staleSince == nil {
            for a in w.agents {
                guard a.state == .working, pushGroup(w) != .child, !isAgentMail(a.prompt) else {
                    if !isWaiting(a) { turns[a.id] = nil } // a prompt does not end the turn
                    continue
                }
                let id = a.id, prompt = inboxHash(a.promptSent ?? "")
                guard turns[id]?.prompt != prompt else { continue }
                turns[id] = (prompt, first ? nil : clock())
                guard opensChat(id) else { continue }
                work { [self] in
                    guard let chat = await readChat(id), let t = AndroidLive.turn(chat.page), turns[id]?.prompt == prompt else { return }
                    turns[id]?.since = t.mine ? t.at : nil
                    liveChanged()
                }
            }
        }
    }

    /// Something the live notification may show changed: each phone gets it shortly, if it did.
    func liveChanged() { sendLive(after: 5_000) }

    private func sendLive(after ms: Int64) {
        guard sender != nil, !livePending, devices.contains(where: { $0.live == true }) else { return }
        livePending = true
        work { [self] in
            await liveDelay(ms)
            livePending = false
            if let more = flushLive() { sendLive(after: more) }
        }
    }

    /// Sends each phone its live state when it differs from what it shows; how long until a phone out of budget may get its.
    private func flushLive() -> Int64? {
        let (rows, plan) = waitingRows(), began = turns.compactMapValues(\.since)
        var wait: Int64?
        for (i, d) in devices.enumerated() where d.live == true {
            let now = silenced ? AndroidLive() : AndroidLive.now(snapshot, rows: rows, plan: plan, turns: began, prefs: d.prefs, profiles: profiles)
            if let sent = liveSent[d.id] ?? (d.liveShown == true ? nil : AndroidLive()), now.same(sent) { continue }
            let ms = silenced ? 0 : budgets[d.id, default: LiveBudget()].take(clock()) // taken away at once
            guard ms == 0 else { wait = min(wait ?? ms, ms); continue }
            liveSent[d.id] = now
            if (d.liveShown == true) == now.empty { devices[i].liveShown = !now.empty; save() }
            let sending = deliver(["live": now.fields(chat: opensChat)], to: d, high: false, collapse: "live")
            // Not taken: the next change, or the next snapshot, sends it again.
            work { [self] in if case .failed? = await sending?.value { liveSent[d.id] = nil; devices.firstIndex { $0.id == d.id }.map { devices[$0].liveShown = true } } }
        }
        return wait
    }

    /// `collapse`: only the newest message of that name waits for a phone that is away.
    @discardableResult
    private func deliver(_ o: [String: Any], to d: AndroidDevice, high: Bool, collapse: String? = nil) -> Task<FCMResult, Never>? {
        var o = o
        o["at"] = Engine.clock
        guard let sender, let plain = Self.encoded(o), plain.count <= Self.maxPayload,
              let key = Base64URL.decode(d.p256dh), let auth = Base64URL.decode(d.auth),
              let sealed = try? WebPushCrypto.encrypt(plain, p256dh: key, auth: auth) else {
            log("android: could not build a message for \(d.tag)")
            return nil
        }
        inFlight += 1
        return Task { @MainActor in
            let r = await sender.send(Base64URL.encode(sealed), to: d.fid, high: high, ttl: PushCenter.ttl, collapse: collapse)
            self.inFlight -= 1
            switch r {
            case .sent: break
            case .gone:
                self.devices.removeAll { $0.id == d.id && $0.fid == d.fid }
                self.save()
                log("android: \(d.tag) is gone, dropped (\(self.devices.count) left)")
            case .failed(let why): log("android: \(d.tag) not sent (\(why))")
            }
            return r
        }
    }

    /// A bot's app notifies. The app opens a note's card at `#chat=<id>`; the page takes an `app:` id to the app (web/app.js).
    func notifyApp(_ n: PushNote, home: String, profiles: [BoardProfile]) {
        guard sender != nil, !silenced else { return }
        var o = PushCenter.fields(n, chat: false).merging(about(home)) { $1 }
        o["chat"] = false // no bubble
        o["kind"] = "app"
        o["takes"] = nil
        for d in devices where d.prefs.wantsApp(n, profiles: profiles) { deliver(o, to: d, high: false) }
    }

    /// A silence ended: one notification to each phone `note` has one for, about no chat; how many.
    func summary(_ note: (PushPrefs) -> PushNote?) -> Int {
        guard sender != nil else { return 0 }
        let phones = devices.compactMap { d in note(d.prefs).map { (d, $0) } }
        for (d, n) in phones { deliver(PushCenter.fields(n, chat: true).merging(["chat": n.cardId.isEmpty]) { $1 }, to: d, high: true) }
        return phones.count
    }

    /// `--push-notice`, to every phone; how many Firebase took.
    func notice(title: String, body: String, url: String?) async -> Int {
        guard let o = try? JSONSerialization.jsonObject(with: PushCenter.noticePayload(title: title, body: body, url: url)) as? [String: Any] else { return 0 }
        var sent = 0
        for d in devices where await deliver(o, to: d, high: false)?.value == .sent { sent += 1 }
        return sent
    }

    // MARK: The phone's routes

    /// What a request is signed over: its path, time and body.
    static func signed(_ path: String, _ time: String, _ body: Data) -> Data { Data("\(path)\n\(time)\n".utf8) + body }

    /// The registered phone that signed the request, or nil.
    func device(path: String, headers: HTTPHeaders, body: Data, now: Int64) -> AndroidDevice? {
        guard let id = headers.first(name: "X-Orca-Device"), let time = headers.first(name: "X-Orca-Time"), let at = Int64(time),
              abs(now.subtractingReportingOverflow(at).partialValue) <= Self.clockSkewMs,
              let sig = headers.first(name: "X-Orca-Signature").flatMap(Base64URL.decode),
              let d = devices.first(where: { $0.id == id }), let secret = Base64URL.decode(d.secret), secret.count == 32,
              HMAC<SHA256>.isValidAuthenticationCode(sig, authenticating: Self.signed(path, time, body), using: SymmetricKey(data: secret)) else { return nil }
        return d
    }

    static func json(_ o: [String: Any], _ status: HTTPResponseStatus = .ok) -> Site.Response {
        Site.Response(status: status, type: "application/json", body: (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data())
    }

    /// `POST /android/…` (the owner's login and the page's own origin already checked). `register` gives the phone its id
    /// and secret; every other route needs a request that secret signed.
    public func handle(path: String, headers: HTTPHeaders, body: Data, now at: Int64? = nil) async -> Site.Response {
        let now = at ?? Engine.clock
        if path == "/android/register" { return register(body, now: now) }
        guard let d = device(path: path, headers: headers, body: body, now: now), let i = devices.firstIndex(where: { $0.id == d.id }) else {
            log("android: refused \(path.prefix(40)) (no registered phone signed it)")
            return Self.json(["error": L("This phone is not registered: turn notifications on again in Settings.")], .forbidden)
        }
        struct Body: Decodable { var fid: String?; var prefs: PushPrefs?; var note: String?; var action: AndroidAction?; var text: String?; var live: Bool? }
        guard let b = try? JSONDecoder().decode(Body.self, from: body) else { return Self.json(["error": "bad request"], .badRequest) }
        switch path {
        case "/android/update":
            // Its prefs changed, or Firebase gave the app a new address.
            if let p = b.prefs { devices[i].prefs = p }
            if let f = b.fid, Self.validFid(f) { devices[i].fid = f }
            if let on = b.live {
                // The app opened, or its switch moved: it shows the state again, also one the person swiped away.
                devices[i].live = on
                liveSent[d.id] = nil
                if !on { devices[i].liveShown = nil }
                liveChanged()
            }
            save()
            return Self.json(["ok": true])
        case "/android/unregister":
            devices.remove(at: i)
            save()
            log("android: \(d.tag) left (\(devices.count) in all)")
            return Self.json(["ok": true])
        case "/android/test":
            if silenced { return Self.json(["ok": false, "silenced": true]) }
            var o = PushCenter.fields(PushNote(cardId: "", kind: .needsYou, title: "Orca Agents", body: L("Notifications work on this phone.")), chat: true)
            o["actions"] = [String]()
            guard case .sent? = await deliver(o, to: d, high: true)?.value else { return Self.json(["ok": false]) }
            return Self.json(["ok": true])
        case "/android/action":
            guard let note = b.note, let action = b.action else { return Self.json(["error": "bad request"], .badRequest) }
            return await act(d.id, note, action, String((b.text ?? "").prefix(16_384)))
        default: return Self.json(["error": "not found"], .notFound)
        }
    }

    static func validFid(_ s: String) -> Bool { (1...200).contains(s.utf8.count) && s.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil }

    /// `{fid, p256dh, auth, prefs}` → `{device, secret}`, the secret only this once. The same app again replaces itself.
    private func register(_ body: Data, now: Int64) -> Site.Response {
        struct Body: Decodable { var fid: String; var p256dh: String; var auth: String; var prefs: PushPrefs?; var live: Bool? }
        guard sender != nil else { return Self.json(["error": L("The computer has no Firebase key for the Android app's notifications.")], .serviceUnavailable) }
        guard let b = try? JSONDecoder().decode(Body.self, from: body), Self.validFid(b.fid), Base64URL.decode(b.auth)?.count == 16,
              let key = Base64URL.decode(b.p256dh), (try? P256.KeyAgreement.PublicKey(x963Representation: key)) != nil else {
            return Self.json(["error": "bad registration"], .badRequest)
        }
        let d = AndroidDevice(id: Self.random(16), fid: b.fid, p256dh: b.p256dh, auth: b.auth, secret: Self.random(32), prefs: b.prefs ?? PushPrefs(), addedAt: now, live: b.live)
        devices.removeAll { $0.fid == b.fid }
        devices = Array((devices + [d]).suffix(Self.maxDevices))
        save()
        liveChanged()
        log("android: \(d.tag) registered (\(devices.count) in all)")
        return Self.json(["device": d.id, "secret": d.secret])
    }

    /// One button of a notification this phone was sent. The chat is read again: anything that happened since (another
    /// answer, a newer prompt or message, a rewind) refuses it, so a stale Approve never reaches a newer prompt.
    private func act(_ device: String, _ noteId: String, _ action: AndroidAction, _ text: String) async -> Site.Response {
        func gone() -> Site.Response { Self.json(["error": L("This was already answered, or the chat moved on."), "gone": true], .conflict) }
        func note() -> AndroidNote? { devices.first { $0.id == device }?.notes.first { $0.id == noteId } }
        guard let n = note() else { return gone() }
        if let done = n.done { return done == action ? Self.json(["ok": true]) : gone() }
        guard n.actions.contains(action) else { return Self.json(["error": "not offered"], .badRequest) }
        if action == .reply, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return Self.json(["error": L("Nothing to send.")], .badRequest) }
        guard acting.insert(noteId).inserted else { return Self.json(["error": L("Still sending the first one.")], .conflict) }
        defer { acting.remove(noteId) }
        guard !movedOn(n) else { return gone() }
        guard let chat = await readChat(n.cardId) else { return Self.json(["error": L("The chat did not answer. Open it in the app.")], .badGateway) }
        guard ChatSpot(chat.page) == n.spot, n.spot.prompt != nil || !chat.page.working else { return gone() }
        let port = chat.target.port, sid = chat.target.sessionId, fence = chat.page.fence
        do {
            var w: ChatWrite?
            switch action {
            case .approve, .deny:
                guard let item = n.spot.prompt, let rev = n.spot.rev, let option = action == .approve ? n.allow : n.deny else { return gone() }
                w = try await port.chatApprove(sid, fence: fence, itemId: item, revision: rev, optionId: option, feedback: nil)
            case .reply:
                if let item = n.spot.prompt {
                    guard let rev = n.spot.rev, let q = n.question else { return gone() }
                    w = try await port.chatAnswer(sid, fence: fence, itemId: item, revision: rev, answers: [ChatAnswer(questionId: q, optionIds: [], other: text)])
                } else { try await sendMessage(chat, n.cardId, text) }
            case .goAhead: try await sendMessage(chat, n.cardId, L("Go ahead"))
            }
            if case .refused(let code, let message)? = w { throw IntentError(code, message) }
        } catch {
            log("android: \(action.rawValue) failed (\(ChatHub.describe(error)))")
            let words = (error as? IntentError)?.message ?? (error as? RPCError)?.message
            return Self.json(["error": words ?? L("The chat did not answer. Open it in the app.")], .badGateway)
        }
        if let i = devices.firstIndex(where: { $0.id == device }), let j = devices[i].notes.firstIndex(where: { $0.id == noteId }) {
            devices[i].notes[j].done = action
            save()
        }
        log("android: \(action.rawValue) from a notification")
        return Self.json(["ok": true])
    }
}

/// `work`'s value, or nil after `seconds` (the work goes on, unheard).
@MainActor
func within<T>(_ seconds: Double, _ work: @escaping @MainActor () async -> T?) async -> T? {
    let (stream, cont) = AsyncStream.makeStream(of: T?.self)
    Task { @MainActor in cont.yield(await work()); cont.finish() }
    let timer = Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); cont.yield(nil); cont.finish() }
    defer { timer.cancel() }
    for await v in stream { return v }
    return nil
}

extension AndroidCenter {
    /// `project` and `group`: its project's name and a short key for it; `floating`: it has none; `bot`: a bot's name,
    /// with `img` (a file under `/avatars/`), `mascot` (with `tile` and `rim`, as `AvatarVM`) or `emoji`: its own picture; `takes`: it takes messages (a group's
    /// member does not), so it may be a target in Android's share sheet.
    static func about(_ cardId: String, _ i: BoardInputs) -> [String: Any] {
        guard let (a, w) = findAgent(id: cardId, in: i.snapshot) else { return [:] }
        let bot = w.bot ?? w.workBot
        var o: [String: Any] = ["project": pushShorten(w.floating ? L("Floating workspace") : ViewModels.projectName(i.snapshot, w), 60),
                                "group": inboxHash(w.isBot ? "bots" : w.floating ? "floating" : w.project)]
        if let bot { o["bot"] = pushShorten(bot, 40) } else if w.floating { o["floating"] = true }
        if canReply(a) { o["takes"] = true }
        // A bot at work in a project's worktree has its picture on its home.
        let home = w.isBot ? w : bot.flatMap { b in i.snapshot.workspaces.first { $0.host == w.host && $0.bot == b } }
        if let home {
            let v = ViewModels.avatar(home, i)
            if v.kind == "image", let p = v.path { o["img"] = (p as NSString).lastPathComponent } else if v.kind == "emoji" { o["emoji"] = v.text }
            else if let m = v.mascot { o["mascot"] = m; o["tile"] = v.tile; o["rim"] = v.rim }
        }
        return o
    }

    /// The same for the page, which hands it to the app when the person opens the chat.
    static func shown(_ cardId: String, _ i: BoardInputs) -> [String: WireValue] {
        about(cardId, i).compactMapValues { v in (v as? Bool).map(WireValue.bool) ?? (v as? String).map(WireValue.string) }
    }

    /// The engine's side: its chats, its Inbox.
    func connect(_ engine: Engine, chats: ChatHub, inbox: Inbox) {
        opensChat = { [unowned engine] in engine.phoneChat(cardId: $0) }
        row = { [unowned inbox] in inbox.rows[$0] }
        inboxOn = { [unowned inbox] in inbox.on }
        waitingRows = { [unowned inbox] in
            guard inbox.on else { return ([], nil) }
            return (inbox.rows.values.filter { !inbox.outOfScope.contains($0.key) }, inbox.aiSetting ? inbox.plan : nil)
        }
        about = { [unowned engine] in Self.about($0, engine.inputs) }
        readChat = { [unowned engine] card in
            await within(5) {
                guard engine.phoneChat(cardId: card), let t = try? await engine.chatTarget(card),
                      let page = try? await t.port.chatTail(t.sessionId, limit: 30) else { return nil }
                return AndroidChat(target: t, page: page)
            }
        }
        sendMessage = { [unowned chats] chat, card, text in
            _ = try await chats.send(chat.target, card, .object(["text": .string(text)]), fence: chat.page.fence)
        }
    }
}
