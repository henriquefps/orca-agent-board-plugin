#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Standard Web Push without a vendor SDK: VAPID (RFC 8292, an ES256 JWT) and the `aes128gcm` payload encryption
// (RFC 8291 over RFC 8188). CryptoKit on the Mac, swift-crypto on Linux (the same API). The phone's board
// (linux/engine, `Push.swift`) uses it; nothing here is Linux-only.

public enum Base64URL {
    public static func encode(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Padded or not; whitespace is ignored. Nil when it is not base64url.
    public static func decode(_ s: String) -> Data? {
        var t = s.filter { !$0.isWhitespace }.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        t = t.replacingOccurrences(of: "=", with: "")
        t += String(repeating: "=", count: (4 - t.count % 4) % 4)
        return Data(base64Encoded: t)
    }
}

public enum WebPushError: Error, Equatable {
    case badKey, badAuth, tooLong, badBody
}

/// RFC 8291: one `aes128gcm` record (RFC 8188) for a subscription's `p256dh` key and `auth` secret.
public enum WebPushCrypto {
    public static let recordSize: UInt32 = 4096
    /// What fits in one record under the 4096-byte body push services take (86-byte header, delimiter, tag).
    public static let maxPlaintext = 3993

    /// The request body: salt ‖ rs ‖ idlen ‖ keyid (the server's public key) ‖ ciphertext ‖ tag. `serverKey` and
    /// `salt` are fresh for each message; tests pass RFC 8291's.
    public static func encrypt(_ plaintext: Data, p256dh: Data, auth: Data,
                               serverKey: P256.KeyAgreement.PrivateKey = .init(), salt: Data? = nil) throws -> Data {
        guard plaintext.count <= maxPlaintext else { throw WebPushError.tooLong }
        guard auth.count == 16 else { throw WebPushError.badAuth }
        guard let ua = try? P256.KeyAgreement.PublicKey(x963Representation: p256dh) else { throw WebPushError.badKey }
        let salt = salt ?? Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        let asPublic = serverKey.publicKey.x963Representation
        let ecdh = try serverKey.sharedSecretFromKeyAgreement(with: ua)
        let (cek, nonce) = keys(ecdh: ecdh, auth: auth, uaPublic: p256dh, asPublic: asPublic, salt: salt)
        // The last (only) record ends with the delimiter 0x02 and no padding.
        let sealed = try AES.GCM.seal(plaintext + [2], using: cek, nonce: AES.GCM.Nonce(data: nonce))
        var out = salt
        withUnsafeBytes(of: recordSize.bigEndian) { out.append(contentsOf: $0) }
        out.append(UInt8(asPublic.count))
        out.append(asPublic)
        out.append(sealed.ciphertext)
        out.append(sealed.tag)
        return out
    }

    /// The receiving side (the user agent): what a push service would deliver. Used by tests and the fake endpoint.
    public static func decrypt(_ body: Data, uaKey: P256.KeyAgreement.PrivateKey, auth: Data) throws -> Data {
        let b = [UInt8](body)
        guard b.count > 21 else { throw WebPushError.badBody }
        let salt = Data(b[0..<16])
        let idlen = Int(b[20])
        guard b.count >= 21 + idlen + 17 else { throw WebPushError.badBody }
        let keyid = Data(b[21..<(21 + idlen)])
        let record = b[(21 + idlen)...]
        guard let asKey = try? P256.KeyAgreement.PublicKey(x963Representation: keyid) else { throw WebPushError.badKey }
        let ecdh = try uaKey.sharedSecretFromKeyAgreement(with: asKey)
        let (cek, nonce) = keys(ecdh: ecdh, auth: auth, uaPublic: uaKey.publicKey.x963Representation, asPublic: keyid, salt: salt)
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce), ciphertext: Data(record.dropLast(16)), tag: Data(record.suffix(16)))
        var plain = [UInt8](try AES.GCM.open(box, using: cek))
        while plain.last == 0 { plain.removeLast() }
        guard plain.last == 2 else { throw WebPushError.badBody }
        return Data(plain.dropLast())
    }

    /// The content encryption key and nonce (RFC 8291 §3.4, RFC 8188 §2.2).
    static func keys(ecdh: SharedSecret, auth: Data, uaPublic: Data, asPublic: Data, salt: Data) -> (SymmetricKey, Data) {
        let ikm = ecdh.hkdfDerivedSymmetricKey(using: SHA256.self, salt: auth,
                                               sharedInfo: Data("WebPush: info\0".utf8) + uaPublic + asPublic, outputByteCount: 32)
        let cek = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data("Content-Encoding: aes128gcm\0".utf8), outputByteCount: 16)
        let nonce = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data("Content-Encoding: nonce\0".utf8), outputByteCount: 12)
        return (cek, nonce.withUnsafeBytes { Data($0) })
    }
}

/// The application server's identity (RFC 8292): a P-256 signing key whose public half the browser gets as
/// `applicationServerKey`; each request carries a JWT signed with it.
public struct VAPID: Sendable {
    public let key: P256.Signing.PrivateKey
    public init(key: P256.Signing.PrivateKey = .init()) { self.key = key }
    public init?(raw: Data) {
        guard let k = try? P256.Signing.PrivateKey(rawRepresentation: raw) else { return nil }
        key = k
    }

    /// The private key as stored (32 bytes).
    public var raw: Data { key.rawRepresentation }
    /// The uncompressed public key (65 bytes), base64url: the browser's `applicationServerKey` and the `k=` parameter.
    public var publicKey: String { Base64URL.encode(key.publicKey.x963Representation) }

    /// `aud` is the push service's origin; the token lives 12 hours (the limit is 24).
    public func jwt(audience: String, subject: String, now: Date = Date()) throws -> String {
        func part(_ o: [String: Any]) throws -> String { Base64URL.encode(try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) }
        let input = try part(["typ": "JWT", "alg": "ES256"]) + "." +
            part(["aud": audience, "exp": Int(now.timeIntervalSince1970) + 12 * 3600, "sub": subject])
        let sig = try key.signature(for: Data(input.utf8))
        return input + "." + Base64URL.encode(sig.rawRepresentation)
    }

    /// The `Authorization` header for a request to `endpoint`.
    public func authorization(endpoint: URL, subject: String, now: Date = Date()) throws -> String {
        "vapid t=\(try jwt(audience: Self.origin(endpoint), subject: subject, now: now)), k=\(publicKey)"
    }

    /// `https://host[:port]` of a URL.
    public static func origin(_ u: URL) -> String {
        "\(u.scheme ?? "https")://\(u.host ?? "")" + (u.port.map { ":\($0)" } ?? "")
    }
}

/// One push: the request a push service takes (RFC 8030 §5).
public enum WebPushRequest {
    public enum Urgency: String, Sendable { case veryLow = "very-low", low, normal, high }

    /// `topic` (≤ 32 base64url characters) makes the push service keep only the newest pending message per topic.
    public static func make(endpoint: URL, p256dh: Data, auth: Data, payload: Data, vapid: VAPID, subject: String,
                            ttl: Int, urgency: Urgency, topic: String? = nil, now: Date = Date()) throws -> URLRequest {
        var r = URLRequest(url: endpoint)
        r.httpMethod = "POST"
        r.httpBody = try WebPushCrypto.encrypt(payload, p256dh: p256dh, auth: auth)
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        r.setValue("aes128gcm", forHTTPHeaderField: "Content-Encoding")
        r.setValue(String(ttl), forHTTPHeaderField: "TTL")
        r.setValue(urgency.rawValue, forHTTPHeaderField: "Urgency")
        if let topic { r.setValue(topic, forHTTPHeaderField: "Topic") }
        r.setValue(try vapid.authorization(endpoint: endpoint, subject: subject, now: now), forHTTPHeaderField: "Authorization")
        return r
    }

    /// A topic for `key`: 32 base64url characters of its SHA-256.
    public static func topic(_ key: String) -> String {
        String(Base64URL.encode(Data(SHA256.hash(data: Data(key.utf8)))).prefix(32))
    }
}

/// The receiving side, as a browser and its push service see a push: a subscription's keys, the body's decryption
/// and the VAPID check. For tests and the fake push endpoint (linux/engine `PushTests`).
public struct PushReceiver: Sendable {
    public let key = P256.KeyAgreement.PrivateKey()
    public let auth = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
    public init() {}

    /// The subscription's `p256dh` (base64url).
    public var p256dh: String { Base64URL.encode(key.publicKey.x963Representation) }
    public var authSecret: String { Base64URL.encode(auth) }

    public func open(_ body: Data) throws -> Data { try WebPushCrypto.decrypt(body, uaKey: key, auth: auth) }

    /// The JWT's claims when `authorization` (`vapid t=…, k=…`) is signed by its own `k` and `k` is `publicKey`.
    public static func verify(authorization: String, publicKey: String) -> [String: Any]? {
        guard authorization.hasPrefix("vapid t=") else { return nil }
        let parts = authorization.dropFirst("vapid ".count).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let t = parts.first(where: { $0.hasPrefix("t=") })?.dropFirst(2), let k = parts.first(where: { $0.hasPrefix("k=") })?.dropFirst(2),
              k == publicKey else { return nil }
        let jwt = t.split(separator: ".").map(String.init)
        guard jwt.count == 3, let kd = Base64URL.decode(String(k)), let pub = try? P256.Signing.PublicKey(x963Representation: kd),
              let sd = Base64URL.decode(jwt[2]), let sig = try? P256.Signing.ECDSASignature(rawRepresentation: sd),
              pub.isValidSignature(sig, for: Data("\(jwt[0]).\(jwt[1])".utf8)),
              let cd = Base64URL.decode(jwt[1]), let claims = try? JSONSerialization.jsonObject(with: cd) as? [String: Any] else { return nil }
        return claims
    }
}
