#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AgentBoardLink

/// Web Push: RFC 8291's worked example (Appendix A), VAPID's JWT and a round trip.
@Suite struct WebPushTests {
    static func b(_ s: String) -> Data { Base64URL.decode(s)! }

    // RFC 8291, Section 5 and Appendix A.
    static let plaintext = b("V2hlbiBJIGdyb3cgdXAsIEkgd2FudCB0byBiZSBhIHdhdGVybWVsb24")
    static let asPrivate = b("yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")
    static let asPublic = b("BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8")
    static let uaPrivate = b("q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94")
    static let uaPublic = b("BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4")
    static let salt = b("DGv6ra1nlYgDCS1FRnbzlw")
    static let auth = b("BTBZMqHH6r4Tts7J_aSIgg")
    static let result = b("""
        DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_y\
        l95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN
        """)

    @Test func rfc8291Vector() throws {
        let server = try P256.KeyAgreement.PrivateKey(rawRepresentation: Self.asPrivate)
        #expect(server.publicKey.x963Representation == Self.asPublic)
        let body = try WebPushCrypto.encrypt(Self.plaintext, p256dh: Self.uaPublic, auth: Self.auth, serverKey: server, salt: Self.salt)
        #expect(body == Self.result)
        // The intermediate key and nonce of Appendix A.
        let ua = try P256.KeyAgreement.PrivateKey(rawRepresentation: Self.uaPrivate)
        let ecdh = try server.sharedSecretFromKeyAgreement(with: ua.publicKey)
        let (cek, nonce) = WebPushCrypto.keys(ecdh: ecdh, auth: Self.auth, uaPublic: Self.uaPublic, asPublic: Self.asPublic, salt: Self.salt)
        #expect(cek.withUnsafeBytes { Data($0) } == Self.b("oIhVW04MRdy2XN9CiKLxTg"))
        #expect(nonce == Self.b("4h_95klXJ5E_qnoN"))
    }

    @Test func rfc8291DecryptsAndRoundTrips() throws {
        let ua = try P256.KeyAgreement.PrivateKey(rawRepresentation: Self.uaPrivate)
        #expect(try WebPushCrypto.decrypt(Self.result, uaKey: ua, auth: Self.auth) == Self.plaintext)
        // A fresh key and salt each time: different bodies, same message.
        let msg = Data(#"{"title":"Fix the build","body":"needs you"}"#.utf8)
        let a = try WebPushCrypto.encrypt(msg, p256dh: Self.uaPublic, auth: Self.auth)
        let c = try WebPushCrypto.encrypt(msg, p256dh: Self.uaPublic, auth: Self.auth)
        #expect(a != c)
        #expect(try WebPushCrypto.decrypt(a, uaKey: ua, auth: Self.auth) == msg)
        // Another auth secret fails.
        #expect(throws: (any Error).self) { try WebPushCrypto.decrypt(a, uaKey: ua, auth: Data(repeating: 1, count: 16)) }
        #expect(throws: WebPushError.tooLong) { try WebPushCrypto.encrypt(Data(count: 4000), p256dh: Self.uaPublic, auth: Self.auth) }
        #expect(throws: WebPushError.badKey) { try WebPushCrypto.encrypt(msg, p256dh: Data(count: 65), auth: Self.auth) }
    }

    @Test func vapidJWTShapeAndSignature() throws {
        let v = VAPID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let endpoint = URL(string: "https://push.example.net:8443/send/abc?x=1")!
        let header = try v.authorization(endpoint: endpoint, subject: "https://example.com", now: now)
        #expect(header.hasPrefix("vapid t="))
        #expect(header.hasSuffix(", k=\(v.publicKey)"))
        let token = String(header.dropFirst("vapid t=".count).prefix { $0 != "," })
        let parts = token.split(separator: ".").map(String.init)
        #expect(parts.count == 3)
        let head = try JSONSerialization.jsonObject(with: Self.b(parts[0])) as! [String: Any]
        #expect(head["alg"] as? String == "ES256" && head["typ"] as? String == "JWT")
        let claims = try JSONSerialization.jsonObject(with: Self.b(parts[1])) as! [String: Any]
        #expect(claims["aud"] as? String == "https://push.example.net:8443")
        #expect(claims["exp"] as? Int == 1_800_000_000 + 12 * 3600)
        #expect(claims["sub"] as? String == "https://example.com")
        // The `k=` key verifies the raw r‖s signature over header.claims.
        let pub = try P256.Signing.PublicKey(x963Representation: Self.b(v.publicKey))
        #expect(Self.b(v.publicKey).count == 65)
        let sig = try P256.Signing.ECDSASignature(rawRepresentation: Self.b(parts[2]))
        #expect(Self.b(parts[2]).count == 64)
        #expect(pub.isValidSignature(sig, for: Data("\(parts[0]).\(parts[1])".utf8)))
        #expect(!pub.isValidSignature(sig, for: Data("\(parts[0]).x".utf8)))
        // The stored raw key gives back the same identity.
        #expect(VAPID(raw: v.raw)?.publicKey == v.publicKey)
        #expect(VAPID(raw: Data(count: 3)) == nil)
    }

    @Test func requestHeaders() throws {
        let r = try WebPushRequest.make(endpoint: URL(string: "https://push.example.net/x")!, p256dh: Self.uaPublic, auth: Self.auth,
                                        payload: Data("hi".utf8), vapid: VAPID(), subject: "https://example.com", ttl: 600,
                                        urgency: .high, topic: WebPushRequest.topic("card-1"))
        #expect(r.httpMethod == "POST")
        #expect(r.value(forHTTPHeaderField: "Content-Encoding") == "aes128gcm")
        #expect(r.value(forHTTPHeaderField: "TTL") == "600")
        #expect(r.value(forHTTPHeaderField: "Urgency") == "high")
        #expect(r.value(forHTTPHeaderField: "Topic")?.count == 32)
        #expect(r.value(forHTTPHeaderField: "Authorization")?.hasPrefix("vapid t=") == true)
        let size: Int = 86 + 2 + 1 + 16
        #expect(r.httpBody?.count == size)
    }
}
