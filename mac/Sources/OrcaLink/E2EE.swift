import Foundation

/// Orca's paired E2EE, framing v2 ("orca-mobile-e2ee/v2"): the client sends a plain-text `e2ee_hello`, the
/// host answers a plain-text `e2ee_ready`, both sides derive per-direction keys from NaCl `box.before` and a
/// transcript of the two messages, and every later WebSocket message is a sealed frame.
public enum E2EECipher: String, Sendable, CaseIterable {
    case xsalsa20Poly1305 = "xsalsa20-poly1305"
    case aes256Gcm = "aes-256-gcm"
}

enum FrameDirection: UInt8 { case clientToHost = 0, hostToClient = 1 }
enum FramePayloadKind: UInt8 { case text = 0, binary = 1 }

public enum E2EEError: Error, Equatable, CustomStringConvertible {
    case invalidReady(String)
    case hostKeyMismatch
    case keyAgreementFailed
    case notReady
    case undecryptable
    case authRejected(code: String?)
    case invalidAuthReply

    public var description: String {
        switch self {
        case .invalidReady(let why): return "The host sent an invalid E2EE ready (\(why))."
        case .hostKeyMismatch: return "The host's public key is not the one pinned at pairing. Refusing to continue."
        case .keyAgreementFailed: return "E2EE key agreement failed."
        case .notReady: return "E2EE is not ready yet."
        case .undecryptable: return "The host sent a frame that does not decrypt."
        case .authRejected(let code): return "The host rejected this device's credential (\(code ?? "no code"))."
        case .invalidAuthReply: return "The host sent an invalid E2EE auth reply."
        }
    }
}

struct E2EEKeySchedule: Equatable {
    var clientToHostKey: [UInt8]
    var hostToClientKey: [UInt8]
    var sessionId: [UInt8]
    var transcriptHash: [UInt8]

    static let saltLabel = Bytes.utf8("orca-mobile-e2ee/v2/salt\0")
    static let infoLabel = Bytes.utf8("orca-mobile-e2ee/v2/session\0")

    /// HKDF-SHA256(sharedSecret, salt = SHA256(label ‖ clientNonce ‖ hostNonce), info = label ‖ SHA256(transcript)), 96 bytes.
    static func derive(sharedSecret: [UInt8], transcript: [UInt8], clientNonce: [UInt8], hostNonce: [UInt8]) -> E2EEKeySchedule {
        precondition(sharedSecret.count == 32 && clientNonce.count == 32 && hostNonce.count == 32)
        let transcriptHash = E2EECrypto.sha256(transcript)
        let salt = E2EECrypto.sha256(saltLabel + clientNonce + hostNonce)
        let okm = E2EECrypto.hkdfSHA256(ikm: sharedSecret, salt: salt, info: infoLabel + transcriptHash, length: 96)
        return E2EEKeySchedule(clientToHostKey: Array(okm[0..<32]), hostToClientKey: Array(okm[32..<64]),
                               sessionId: Array(okm[64..<96]), transcriptHash: transcriptHash)
    }
}

/// The hello/ready pair as the transcript reads it.
struct E2EEHandshakeRecord {
    struct Context: Equatable {
        var proto = "orca-mobile-e2ee", initiator = "mobile", responder = "desktop", transport = "direct"
        var relayHostId: String?
    }
    var clientPublicKey: [UInt8]
    var clientNonce: [UInt8]
    var offeredCiphers: [E2EECipher]?
    var helloContext: Context
    var hostPublicKey: [UInt8]
    var hostNonce: [UInt8]
    var selectedCipher: E2EECipher?
    var readyContext: Context

    static let domain = "orca-mobile-e2ee/v2/transcript"

    /// Length-prefixed `(name, value)` fields (u32 big-endian lengths), in Orca's order.
    func transcript() -> [UInt8] {
        var fields: [(String, [UInt8])] = [
            ("domain", Bytes.utf8(Self.domain)),
            ("mobile-to-desktop.type", Bytes.utf8("e2ee_hello")),
            ("mobile-to-desktop.version", Bytes.uint32BE(2)),
            ("mobile-to-desktop.client-public-key", clientPublicKey),
            ("mobile-to-desktop.client-nonce", clientNonce),
            ("mobile-to-desktop.capabilities.framing", Self.numberList([2])),
            ("mobile-to-desktop.capabilities.payload-kinds", Self.stringList(["text", "binary"])),
        ]
        if let offeredCiphers {
            fields.append(("mobile-to-desktop.capabilities.ciphers", Self.stringList(offeredCiphers.map(\.rawValue))))
        }
        fields += Self.contextFields("mobile-to-desktop", helloContext)
        fields += [
            ("desktop-to-mobile.type", Bytes.utf8("e2ee_ready")),
            ("desktop-to-mobile.version", Bytes.uint32BE(2)),
            ("desktop-to-mobile.desktop-public-key", hostPublicKey),
            ("desktop-to-mobile.client-nonce-echo", clientNonce),
            ("desktop-to-mobile.desktop-nonce", hostNonce),
            ("desktop-to-mobile.selection.framing", Bytes.uint32BE(2)),
            ("desktop-to-mobile.selection.payload-kinds", Self.stringList(["text", "binary"])),
        ]
        if let selectedCipher { fields.append(("desktop-to-mobile.selection.cipher", Bytes.utf8(selectedCipher.rawValue))) }
        fields += Self.contextFields("desktop-to-mobile", readyContext)
        var out: [UInt8] = []
        for (name, value) in fields {
            let n = Bytes.utf8(name)
            out += Bytes.uint32BE(UInt32(n.count)) + n + Bytes.uint32BE(UInt32(value.count)) + value
        }
        return out
    }

    static func contextFields(_ prefix: String, _ c: Context) -> [(String, [UInt8])] {
        [("\(prefix).context.protocol", Bytes.utf8(c.proto)),
         ("\(prefix).context.initiator", Bytes.utf8(c.initiator)),
         ("\(prefix).context.responder", Bytes.utf8(c.responder)),
         ("\(prefix).context.transport", Bytes.utf8(c.transport)),
         ("\(prefix).context.relay-host-id", Bytes.utf8(c.relayHostId ?? ""))]
    }

    static func numberList(_ v: [UInt32]) -> [UInt8] { v.reduce(Bytes.uint32BE(UInt32(v.count))) { $0 + Bytes.uint32BE($1) } }
    static func stringList(_ v: [String]) -> [UInt8] {
        v.reduce(Bytes.uint32BE(UInt32(v.count))) { acc, s in let b = Bytes.utf8(s); return acc + Bytes.uint32BE(UInt32(b.count)) + b }
    }
}

/// One v2 frame. XSalsa20-Poly1305: nonce(24) ‖ secretbox(header(42) ‖ payload). AES-256-GCM: IV(12) ‖ tag(16) ‖
/// ciphertext, with the header as AAD. The header (session id ‖ direction ‖ kind ‖ counter) and the counter
/// make every frame single-use: a replayed, reordered or reflected frame fails to open.
enum E2EEFrame {
    static let headerLength = 32 + 1 + 1 + 8
    static let frameVersion: UInt8 = 2

    static func header(sessionId: [UInt8], direction: FrameDirection, kind: FramePayloadKind, counter: UInt64) -> [UInt8] {
        sessionId + [direction.rawValue, kind.rawValue] + Bytes.uint64BE(counter)
    }

    static func nonce(sessionId: [UInt8], direction: FrameDirection, kind: FramePayloadKind, counter: UInt64) -> [UInt8] {
        Array(sessionId[0..<12]) + [frameVersion, direction.rawValue, kind.rawValue, 0] + Bytes.uint64BE(counter)
    }

    static func aesIV(sessionId: [UInt8], direction: FrameDirection, kind: FramePayloadKind, counter: UInt64) -> [UInt8] {
        [sessionId[0], sessionId[1], frameVersion, direction.rawValue << 1 | kind.rawValue] + Bytes.uint64BE(counter)
    }

    static func seal(_ payload: [UInt8], key: [UInt8], sessionId: [UInt8], direction: FrameDirection,
                     kind: FramePayloadKind, counter: UInt64, cipher: E2EECipher) throws -> [UInt8] {
        let head = header(sessionId: sessionId, direction: direction, kind: kind, counter: counter)
        switch cipher {
        case .aes256Gcm:
            return try E2EECrypto.aesGcmSeal(payload, iv: aesIV(sessionId: sessionId, direction: direction, kind: kind, counter: counter), key: key, aad: head)
        case .xsalsa20Poly1305:
            let n = nonce(sessionId: sessionId, direction: direction, kind: kind, counter: counter)
            return n + E2EECrypto.secretboxSeal(head + payload, nonce: n, key: key)
        }
    }

    static func open(_ frame: [UInt8], key: [UInt8], sessionId: [UInt8], direction: FrameDirection,
                     kind: FramePayloadKind, expectedCounter: UInt64, cipher: E2EECipher) -> [UInt8]? {
        let head = header(sessionId: sessionId, direction: direction, kind: kind, counter: expectedCounter)
        switch cipher {
        case .aes256Gcm:
            let iv = aesIV(sessionId: sessionId, direction: direction, kind: kind, counter: expectedCounter)
            guard frame.count >= 28, Bytes.constantTimeEqual(Array(frame[0..<12]), iv) else { return nil }
            return E2EECrypto.aesGcmOpen(frame, iv: iv, key: key, aad: head)
        case .xsalsa20Poly1305:
            guard frame.count >= 24 + 16 + headerLength else { return nil }
            let n = nonce(sessionId: sessionId, direction: direction, kind: kind, counter: expectedCounter)
            guard Bytes.constantTimeEqual(Array(frame[0..<24]), n),
                  let plain = E2EECrypto.secretboxOpen(Array(frame[24...]), nonce: n, key: key),
                  Bytes.constantTimeEqual(Array(plain[0..<headerLength]), head) else { return nil }
            return Array(plain[headerLength...])
        }
    }
}

/// The client side of one socket's E2EE v2 session.
final class E2EEv2ClientSession {
    let keyPair: E2EECrypto.KeyPair
    let clientNonce: [UInt8]
    let pinnedHostKey: [UInt8]
    let offeredCiphers: [E2EECipher]?
    private(set) var schedule: E2EEKeySchedule?
    private(set) var cipher: E2EECipher = .xsalsa20Poly1305
    private var outbound: UInt64 = 0
    private var inbound: UInt64 = 0
    private let context = E2EEHandshakeRecord.Context()

    /// `ciphers` nil sends the hello without a cipher list (the only form older v2 hosts accept): XSalsa20.
    init(hostPublicKey: [UInt8], ciphers: [E2EECipher]? = nil, keyPair: E2EECrypto.KeyPair = .generate(), clientNonce: [UInt8] = Bytes.randomBytes(32)) {
        precondition(clientNonce.count == 32)
        self.keyPair = keyPair
        self.clientNonce = clientNonce
        self.pinnedHostKey = hostPublicKey
        self.offeredCiphers = (ciphers?.isEmpty ?? true) ? nil : ciphers
    }

    var helloObject: [String: Any] {
        var caps: [String: Any] = ["framing": [2], "payloadKinds": ["text", "binary"]]
        if let offeredCiphers { caps["ciphers"] = offeredCiphers.map(\.rawValue) }
        return ["type": "e2ee_hello", "v": 2,
                "clientPublicKeyB64": Base64.encode(keyPair.publicKey),
                "clientNonceB64": Base64.encode(clientNonce),
                "capabilities": caps,
                "context": ["protocol": context.proto, "initiator": context.initiator, "responder": context.responder, "transport": context.transport]]
    }

    func helloText() -> String { JSONText.encode(helloObject) }

    var isReady: Bool { schedule != nil }
    var transcriptHashB64: String? { schedule.map { Base64.encode($0.transcriptHash) } }

    /// Checks the host's `e2ee_ready` exactly as Orca's client does (exact keys, echoed nonce, matching
    /// selection and context, the pinned host key) and derives the keys.
    func acceptReady(_ text: String) throws {
        guard let ready = JSONText.decodeObject(text) else { throw E2EEError.invalidReady("not JSON") }
        let hasCiphers = offeredCiphers != nil
        guard Set(ready.keys) == ["type", "v", "desktopPublicKeyB64", "clientNonceB64", "desktopNonceB64", "selection", "context"] else {
            throw E2EEError.invalidReady("unexpected fields")
        }
        guard ready["type"] as? String == "e2ee_ready", JSONText.int(ready["v"]) == 2 else { throw E2EEError.invalidReady("type or version") }
        guard let sel = ready["selection"] as? [String: Any],
              Set(sel.keys) == (hasCiphers ? ["framing", "payloadKinds", "cipher"] : ["framing", "payloadKinds"]),
              JSONText.int(sel["framing"]) == 2, sel["payloadKinds"] as? [String] == ["text", "binary"] else {
            throw E2EEError.invalidReady("selection")
        }
        var selected: E2EECipher?
        if hasCiphers {
            guard let c = (sel["cipher"] as? String).flatMap(E2EECipher.init(rawValue:)), offeredCiphers!.contains(c) else {
                throw E2EEError.invalidReady("cipher")
            }
            selected = c
        }
        guard ready["clientNonceB64"] as? String == Base64.encode(clientNonce) else { throw E2EEError.invalidReady("nonce echo") }
        guard let ctx = ready["context"] as? [String: Any], Set(ctx.keys) == ["protocol", "initiator", "responder", "transport"],
              ctx["protocol"] as? String == context.proto, ctx["initiator"] as? String == context.initiator,
              ctx["responder"] as? String == context.responder, ctx["transport"] as? String == context.transport else {
            throw E2EEError.invalidReady("context")
        }
        guard let hostKeyB64 = ready["desktopPublicKeyB64"] as? String, hostKeyB64.count == 44,
              let hostKey = Base64.decodeCanonical(hostKeyB64, length: 32),
              let nonceB64 = ready["desktopNonceB64"] as? String, nonceB64.count == 44,
              let hostNonce = Base64.decodeCanonical(nonceB64, length: 32) else {
            throw E2EEError.invalidReady("key or nonce encoding")
        }
        guard Bytes.constantTimeEqual(hostKey, pinnedHostKey) else { throw E2EEError.hostKeyMismatch }
        guard let shared = E2EECrypto.boxBeforeNM(peerPublicKey: pinnedHostKey, secretKey: keyPair.secretKey) else {
            throw E2EEError.keyAgreementFailed
        }
        let record = E2EEHandshakeRecord(clientPublicKey: keyPair.publicKey, clientNonce: clientNonce, offeredCiphers: offeredCiphers,
                                         helloContext: context, hostPublicKey: hostKey, hostNonce: hostNonce,
                                         selectedCipher: selected, readyContext: context)
        schedule = E2EEKeySchedule.derive(sharedSecret: shared, transcript: record.transcript(), clientNonce: clientNonce, hostNonce: hostNonce)
        cipher = selected ?? .xsalsa20Poly1305
    }

    func sealText(_ text: String) throws -> String { Base64.encode(try seal(Bytes.utf8(text), kind: .text)) }
    func sealBinary(_ bytes: [UInt8]) throws -> [UInt8] { try seal(bytes, kind: .binary) }

    func openText(_ frame: String) -> String? {
        guard let bytes = Base64.decodeCanonical(frame), let plain = open(bytes, kind: .text) else { return nil }
        return String(bytes: plain, encoding: .utf8)
    }

    func openBinary(_ frame: [UInt8]) -> [UInt8]? { open(frame, kind: .binary) }

    private func seal(_ payload: [UInt8], kind: FramePayloadKind) throws -> [UInt8] {
        guard let s = schedule else { throw E2EEError.notReady }
        let frame = try E2EEFrame.seal(payload, key: s.clientToHostKey, sessionId: s.sessionId, direction: .clientToHost,
                                       kind: kind, counter: outbound, cipher: cipher)
        outbound += 1
        return frame
    }

    private func open(_ frame: [UInt8], kind: FramePayloadKind) -> [UInt8]? {
        guard let s = schedule, let plain = E2EEFrame.open(frame, key: s.hostToClientKey, sessionId: s.sessionId, direction: .hostToClient,
                                                           kind: kind, expectedCounter: inbound, cipher: cipher) else { return nil }
        inbound += 1
        return plain
    }

    // MARK: Auth

    /// `e2ee_auth` v2 with a device token, sealed. `clientCapabilities` only for hosts that take them on token auth.
    func sealTokenAuth(deviceToken: String, clientCapabilities: [String]?) throws -> String {
        guard let th = transcriptHashB64 else { throw E2EEError.notReady }
        var o: [String: Any] = ["type": "e2ee_auth", "v": 2, "transcriptHashB64": th, "deviceToken": deviceToken]
        if let clientCapabilities { o["clientCapabilities"] = clientCapabilities }
        return try sealText(JSONText.encode(o))
    }

    /// The reply must be exactly `{type: e2ee_authenticated, v: 2, transcriptHashB64}` echoing this session.
    func classifyAuthReply(_ plaintext: String) throws {
        guard let reply = JSONText.decodeObject(plaintext) else { throw E2EEError.invalidAuthReply }
        if Set(reply.keys) == ["type", "v", "transcriptHashB64"], reply["type"] as? String == "e2ee_authenticated",
           JSONText.int(reply["v"]) == 2, reply["transcriptHashB64"] as? String == transcriptHashB64 {
            return
        }
        let code = (reply["error"] as? [String: Any])?["code"] as? String
        throw E2EEError.authRejected(code: code)
    }
}

/// JSON text helpers over JSONSerialization (Orca's frames are plain JSON objects).
enum JSONText {
    static func encode(_ o: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }

    static func decode(_ s: String) -> Any? { try? JSONSerialization.jsonObject(with: Data(s.utf8), options: [.fragmentsAllowed]) }
    static func decodeObject(_ s: String) -> [String: Any]? { decode(s) as? [String: Any] }

    /// An integer that is not a JSON boolean.
    static func int(_ v: Any?) -> Int? {
        guard let n = v as? NSNumber, !isBoolean(n) else { return nil }
        let d = n.doubleValue
        return d == d.rounded() ? Int(d) : nil
    }

    static func isTrue(_ v: Any?) -> Bool {
        guard let n = v as? NSNumber, isBoolean(n) else { return false }
        return n.boolValue
    }

    /// A JSON `true`/`false`, not the numbers 1 and 0. Foundation on Linux has no CFGetTypeID; there booleans are the
    /// private `__NSCFBoolean` class.
    static func isBoolean(_ n: NSNumber) -> Bool {
        #if canImport(Darwin)
        return CFGetTypeID(n) == CFBooleanGetTypeID()
        #else
        return String(describing: type(of: n)).contains("Boolean")
        #endif
    }
}
