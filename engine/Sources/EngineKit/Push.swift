import AgentBoardCore
import AgentBoardLink
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NIOHTTP1
import OrcaLink

// `--serve`: notifications on the phone with standard Web Push (docs/phone.md, "Notifications"). The engine holds a
// VAPID key (the computer's keyring), the phones' subscriptions (a 0600 file) and sends one push per card state change
// (Core's `PushWatch`), encrypted for each phone (AgentBoardLink's `WebPush`). Sends run in their own tasks with
// timeouts, never in the board's loop. Logs name a subscription by a short hash, never its endpoint or keys, and never
// the message text.

/// One phone's subscription (`PushSubscription.toJSON()` in the browser) and what it wants notified.
public struct PushSubscriber: Codable, Equatable, Sendable {
    public var endpoint: String
    public var p256dh: String
    public var auth: String
    public var prefs: PushPrefs
    public var addedAt: Int64

    /// A short, stable name for logs (a hash of the endpoint).
    public var tag: String { String(WebPushRequest.topic(endpoint).prefix(8)) }

    /// `{"subscription": {"endpoint", "keys": {"p256dh", "auth"}}, "prefs": {…}}` from the browser, checked: an https
    /// endpoint, a P-256 key and a 16-byte secret.
    public static func parse(_ body: Data, now: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> PushSubscriber? {
        struct Keys: Decodable { var p256dh: String; var auth: String }
        struct Sub: Decodable { var endpoint: String; var keys: Keys }
        struct Body: Decodable { var subscription: Sub; var prefs: PushPrefs? }
        guard let b = try? JSONDecoder().decode(Body.self, from: body) else { return nil }
        let s = b.subscription
        guard validEndpoint(s.endpoint), let key = Base64URL.decode(s.keys.p256dh), key.count == 65,
              let auth = Base64URL.decode(s.keys.auth), auth.count == 16 else { return nil }
        return PushSubscriber(endpoint: s.endpoint, p256dh: s.keys.p256dh, auth: s.keys.auth, prefs: b.prefs ?? PushPrefs(), addedAt: now)
    }

    public static func validEndpoint(_ s: String) -> Bool {
        guard s.count <= 2048, let u = URL(string: s), u.scheme == "https", let h = u.host, !h.isEmpty else { return false }
        return true
    }
}

/// The subscriptions file: `push-subscriptions.json` in the config folder, mode 0600, written atomically.
public struct PushSubscriberFile: Sendable {
    public var path: String
    public init(path: String) { self.path = path }

    public func load() -> [PushSubscriber] {
        guard let d = FileManager.default.contents(atPath: path) else { return [] }
        return (try? JSONDecoder().decode([PushSubscriber].self, from: d)) ?? []
    }

    public func save(_ subs: [PushSubscriber]) {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? e.encode(subs) else { return }
        Self.write(data, to: path)
    }

    /// Atomically, mode 0600, its folder 0700 when made here.
    @discardableResult
    static func write(_ data: Data, to path: String) -> Bool {
        let dir = (path as NSString).deletingLastPathComponent
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let tmp = "\(dir)/.push.\(getpid()).\(UInt32.random(in: 0...UInt32.max)).tmp"
        guard fm.createFile(atPath: tmp, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
        chmod(tmp, 0o600)
        if rename(tmp, path) == 0 { return true }
        unlink(tmp)
        return false
    }
}

/// Posts one push; the push service's status, or nil when it was not reached.
public protocol PushTransport: Sendable {
    func post(_ request: URLRequest) async -> Int?
}

public struct URLSessionPushTransport: PushTransport {
    let session: URLSession
    public init() {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 20
        c.httpCookieStorage = nil
        c.urlCache = nil
        session = URLSession(configuration: c)
    }
    public func post(_ request: URLRequest) async -> Int? {
        guard let (_, r) = try? await session.data(for: request) else { return nil }
        return (r as? HTTPURLResponse)?.statusCode
    }
}

/// The VAPID key: the item `dev.hfps.agent-board.push` / `vapid` in the Secret Service or the Keychain (made once), never a file.
public enum PushKeys {
    public static let service = "dev.hfps.\(Platform.name).push"

    public static func load() throws -> VAPID {
        let store = CredentialStore(service: service)
        if let text = try store.loadText(account: "vapid"), let raw = Base64URL.decode(text), let v = VAPID(raw: raw) { return v }
        let v = VAPID()
        try store.saveText(Base64URL.encode(v.raw), account: "vapid", label: "Orca Agents phone notifications (Web Push key)")
        log("push: made the Web Push key, in \(Platform.keyStore)")
        return v
    }
}

/// The phones' subscriptions and the sending.
@MainActor
public final class PushCenter {
    /// VAPID's `sub`: the project's page (RFC 8292 asks for a contact; nothing personal).
    public static let subject = "https://github.com/henriquefps/orca-agent-board-plugin"
    /// A notification waits at most this long for a phone that is off.
    static let ttl = 6 * 3600

    public let vapid: VAPID?
    let file: PushSubscriberFile
    let transport: PushTransport
    public private(set) var subscribers: [PushSubscriber]
    var watch = PushWatch()
    /// Whether a card's chat opens in the phone's chat: an Inbox note's tap opens the chat, else the Inbox tab.
    public var opensChat: (_ cardId: String) -> Bool = { _ in true }
    /// The Android app's phones (Android.swift): the same notes, over Firebase.
    public var android: AndroidCenter? { didSet { android?.silenced = silence.state.held } }
    /// While it holds, nothing goes to any phone.
    public let silence: Silence
    /// What the phones show of the silence changed (`Silence.wire`).
    public var onSilence: () -> Void = {}
    /// The bots' apps (BotApps.swift): whether one notified in a turn that just ended, what the silence held of theirs, and
    /// that its summary told it.
    var appNotified: (_ cardId: String) -> Bool = { _ in false }
    var heldApps: () -> [PushNote] = { [] }
    var toldHeldApps: () -> Void = {}
    /// The board as last read, for the summary at a silence's end; and what the silence held back.
    private var last: (snap: BoardSnapshot, profiles: [BoardProfile])?
    private var heldBack = 0
    /// The silence as `onSilence` last told it.
    private var told: WireValue?
    /// Sends started and not finished (tests wait on it).
    public private(set) var inFlight = 0

    public init(vapid: VAPID?, file: PushSubscriberFile, transport: PushTransport = URLSessionPushTransport(), silence: Silence? = nil) {
        self.vapid = vapid; self.file = file; self.transport = transport; self.silence = silence ?? Silence(file: nil)
        subscribers = file.load()
    }

    /// A new snapshot: one push per card that changed into a kind, to each phone that wants it (its kinds, which chats
    /// and, when it asks, the board's `profiles`). `inbox`: the Inbox rows that entered Waiting on you; a phone that
    /// wants one gets it instead of the board's note for the same card (one note per turn end, opening its chat).
    public func observe(_ snap: BoardSnapshot, profiles: [BoardProfile] = [], inbox: [PushNote] = []) {
        var notes = watch.update(snap).map { n in var n = n; n.byApp = n.kind == .finished && appNotified(n.cardId); return n }, inbox = inbox
        last = (snap, profiles)
        if holdBack(Set((notes + inbox).map(\.cardId)).count) { notes = []; inbox = [] }
        android?.observe(snap, notes: notes, profiles: profiles, inbox: inbox)
        guard vapid != nil else { return }
        for s in subscribers {
            for n in Self.wanted(notes, inbox: inbox, by: s.prefs, profiles: profiles) {
                send(s, payload: payload(n), urgency: n.kind == .needsYou ? .high : .normal, topic: WebPushRequest.topic(n.cardId))
            }
        }
    }

    /// What one phone gets of a snapshot's notes: its Inbox rows, then the board's notes for the other cards.
    static func wanted(_ notes: [PushNote], inbox: [PushNote], by prefs: PushPrefs, profiles: [BoardProfile]) -> [PushNote] {
        let rows = inbox.filter { prefs.wants($0, profiles: profiles) }
        let cards = Set(rows.map(\.cardId))
        return rows + notes.filter { !cards.contains($0.cardId) && prefs.wants($0, profiles: profiles) }
    }

    /// An Inbox row the AI analysis moved into Waiting on you, after its snapshot: to each phone that wants it.
    public func notify(_ n: PushNote, profiles: [BoardProfile] = []) {
        if holdBack(1) { return }
        android?.notify(n, profiles: profiles)
        guard vapid != nil else { return }
        for s in subscribers where s.prefs.wants(n, profiles: profiles) {
            send(s, payload: payload(n), urgency: .high, topic: WebPushRequest.topic(n.cardId))
        }
    }

    /// A bot's app notifies: to each phone that takes the bots' apps, in place of that bot's older one. False: held, for the
    /// silence's summary. `home`: the bot's card, for its picture on Android.
    func notifyApp(_ n: PushNote, home: String) -> Bool {
        if holdBack(1) { return false }
        let profiles = last?.profiles ?? []
        android?.notifyApp(n, home: home, profiles: profiles)
        for s in subscribers where vapid != nil && s.prefs.wantsApp(n, profiles: profiles) {
            send(s, payload: payload(n), urgency: .normal, topic: WebPushRequest.topic(n.cardId))
        }
        return true
    }

    // MARK: Silence

    /// Whether `n` new notes stay here: what came before a silence's end is only counted in its summary.
    private func holdBack(_ n: Int) -> Bool {
        let was = silence.state.held
        checkSilence()
        guard was || silence.state.held else { return false }
        heldBack += n
        return true
    }

    /// The silence may have begun or ended, by the clock or from a phone. At its end each phone gets one notification if
    /// agents wait then, among the chats and kinds it wants. After a restart, that needs the board's first read.
    public func checkSilence() {
        silence.reload()
        let now = silence.end != nil
        defer {
            let state = silence.wire
            if state != told { told = state; onSilence() }
        }
        guard now != silence.state.held, now || last != nil else { return }
        silence.setHeld(now)
        android?.silenced = now
        guard !now, let last else { heldBack = 0; return log("silence: on") }
        let rows = android?.waitingRows().rows ?? []
        let held = heldApps()
        toldHeldApps()
        func summary(_ prefs: PushPrefs) -> PushNote? {
            let apps = held.filter { prefs.wantsApp($0, profiles: last.profiles) }
            let n = prefs.needsYou ? AndroidLive.now(last.snap, rows: rows, plan: nil, turns: [:], prefs: prefs, profiles: last.profiles).waiting : 0
            if n == 0, apps.count < 2 { return apps.first }
            return PushNote(cardId: "", kind: .needsYou, title: n == 0 ? L("%d bot apps have news", apps.count) : L(n == 1 ? "%d agent waits for you" : "%d agents wait for you", n),
                            body: apps.isEmpty ? L("Notifications are back on.") : pushShorten(apps.map(\.title).joined(separator: " · ")))
        }
        var phones = android?.summary(summary) ?? 0
        for s in subscribers where vapid != nil {
            guard let n = summary(s.prefs) else { continue }
            phones += 1
            send(s, payload: payload(n), urgency: .high, topic: WebPushRequest.topic("silence"))
        }
        log("silence: off, \(heldBack) held back, a summary to \(phones) phones")
    }

    /// What the service worker reads (`push-sw.js`): no tokens, paths or links, only the card's text and id, and for an
    /// Inbox note its row and whether the chat opens on the phone (a tap opens the chat, else the Inbox tab).
    func payload(_ n: PushNote) -> Data { Self.payload(n, chat: n.inbox == nil || opensChat(n.cardId)) }
    static func payload(_ n: PushNote, chat: Bool = true) -> Data {
        (try? JSONSerialization.data(withJSONObject: fields(n, chat: chat), options: [.sortedKeys])) ?? Data()
    }
    static func fields(_ n: PushNote, chat: Bool) -> [String: Any] {
        var o: [String: Any] = ["title": n.title, "body": n.body, "id": n.cardId, "kind": n.kind.rawValue]
        if let row = n.inbox { o["inbox"] = row; o["chat"] = chat }
        return o
    }

    /// `--push-notice`: `{title, body, url?}`, `url` only when it is an https link (the service worker opens it on tap).
    static func noticePayload(title: String, body: String, url: String?) -> Data {
        var o: [String: Any] = ["title": title, "body": body, "kind": "notice"]
        if let url, let u = URL(string: url), u.scheme?.lowercased() == "https", u.host?.isEmpty == false { o["url"] = url }
        return (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// One push to every subscribed phone, waiting for each answer; how many the push services accepted.
    public func notice(title: String, body: String, url: String?) async -> Int {
        let payload = Self.noticePayload(title: title, body: body, url: url)
        var sent = 0
        for s in subscribers {
            if let c = await send(s, payload: payload, urgency: .normal, topic: nil)?.value, (200..<300).contains(c) { sent += 1 }
        }
        return sent
    }

    @discardableResult
    func send(_ s: PushSubscriber, payload: Data, urgency: WebPushRequest.Urgency, topic: String?) -> Task<Int?, Never>? {
        guard let vapid, let url = URL(string: s.endpoint), let key = Base64URL.decode(s.p256dh), let auth = Base64URL.decode(s.auth),
              let req = try? WebPushRequest.make(endpoint: url, p256dh: key, auth: auth, payload: payload, vapid: vapid,
                                                 subject: Self.subject, ttl: Self.ttl, urgency: urgency, topic: topic) else {
            log("push: could not build a push for \(s.tag)")
            return nil
        }
        inFlight += 1
        let transport = self.transport
        return Task { @MainActor in
            let status = await transport.post(req)
            self.inFlight -= 1
            self.result(s, status)
            return status
        }
    }

    func result(_ s: PushSubscriber, _ status: Int?) {
        switch status {
        case let c? where (200..<300).contains(c): break
        case 404?, 410?:
            subscribers.removeAll { $0.endpoint == s.endpoint }
            file.save(subscribers)
            log("push: \(s.tag) is gone (\(status!)), dropped (\(subscribers.count) left)")
        case let c?: log("push: \(s.tag) answered \(c)")
        case nil: log("push: \(s.tag) not reached")
        }
    }

    // MARK: The PWA's routes

    /// `/push/…` from the owner's PWA (access already checked), or nil for any other path.
    public func handle(method: String, path: String, body: Data) async -> Site.Response? {
        func json(_ o: [String: Any], _ status: HTTPResponseStatus = .ok) -> Site.Response {
            Site.Response(status: status, type: "application/json",
                          body: (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data())
        }
        guard path.hasPrefix("/push/") else { return nil }
        guard let vapid else { return json(["error": "Notifications need \(Platform.keyStore) on the computer."], .serviceUnavailable) }
        switch (method, path) {
        case ("GET", "/push/key"):
            return json(["publicKey": vapid.publicKey])
        case ("POST", "/push/subscribe"):
            guard let s = PushSubscriber.parse(body) else { return json(["error": "bad subscription"], .badRequest) }
            if let i = subscribers.firstIndex(where: { $0.endpoint == s.endpoint }) {
                subscribers[i].prefs = s.prefs; subscribers[i].p256dh = s.p256dh; subscribers[i].auth = s.auth
            } else {
                subscribers.append(s)
                log("push: \(s.tag) subscribed (\(subscribers.count) in all)")
            }
            file.save(subscribers)
            return json(["ok": true])
        case ("POST", "/push/unsubscribe"):
            guard let e = Self.endpoint(body) else { return json(["error": "bad request"], .badRequest) }
            if subscribers.contains(where: { $0.endpoint == e }) {
                subscribers.removeAll { $0.endpoint == e }
                file.save(subscribers)
                log("push: a subscription left (\(subscribers.count) in all)")
            }
            return json(["ok": true])
        case ("POST", "/push/test"):
            guard let e = Self.endpoint(body), let s = subscribers.first(where: { $0.endpoint == e }) else {
                return json(["error": "not subscribed"], .notFound)
            }
            checkSilence()
            if silence.state.held { return json(["ok": false, "silenced": true]) }
            let n = PushNote(cardId: "", kind: .needsYou, title: "Orca Agents", body: L("Notifications work on this phone."))
            let status = await send(s, payload: Self.payload(n), urgency: .high, topic: nil)?.value
            return json(["ok": status.map { (200..<300).contains($0) } ?? false, "status": status ?? 0])
        default:
            return json(["error": "not found"], .notFound)
        }
    }

    static func endpoint(_ body: Data) -> String? {
        (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["endpoint"] as? String
    }
}
