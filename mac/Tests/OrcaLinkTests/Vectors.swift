import Foundation
@testable import OrcaLink

/// Test vectors. NaCl's from "Cryptography in NaCl" (Bernstein), checked against libsodium; HKDF from RFC 5869;
/// AES-GCM from the GCM spec (McGrew & Viega, test case 14). The Orca v2 key schedule and frame vectors come
/// from an independent Python port of Orca's TypeScript (hashlib/hmac + libsodium via ctypes), so they pin the
/// byte layout this Swift code must match; live connections to Orca hosts confirmed the same layout.
enum V {
    static func h(_ s: String) -> [UInt8] { Bytes.fromHex(s)! }

    static let aliceSk = h("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
    static let alicePk = h("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
    static let bobSk = h("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb")
    static let bobPk = h("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f")
    /// HSalsa20(X25519(alice, bob)): NaCl's `firstkey`.
    static let firstKey = h("1b27556473e985d462cd51197a9a46c76009549eac6474f206c4ee0844f68389")
    static let secretboxNonce = h("69696ee955b62b73cd62bda875fc73d68219e0036b7a0b37")
    static let secretboxMessage = h("be075fc53c81f2d5cf141316ebeb0c7b5228c52a4c62cbd44b66849b64244ffce5ecbaaf33bd751a1ac728d45e6c61296cdc3c01233561f41db66cce314adb310e3be8250c46f06dceea3a7fa1348057e2f6556ad6b1318a024a838f21af1fde048977eb48f59ffd4924ca1c60902e52f0a089bc76897040e082f937763848645e0705")
    static let secretboxBox = h("f3ffc7703f9400e52a7dfb4b3d3305d98e993b9f48681273c29650ba32fc76ce48332ea7164d96a4476fb8c531a1186ac0dfc17c98dce87b4da7f011ec48c97271d2c20f9b928fe2270d6fb863d51738b48eeee314a7cc8ab932164548e526ae90224368517acfeabd6bb3732bc0e9da99832b61ca01b6de56244a9e88d5f9b37973f622a43d14a6599b1f654cb45a74e355a5")

    /// The client (alice) dials the host (bob) with these nonces.
    static let clientNonce = (0..<32).map { UInt8($0) }
    static let hostNonce = (32..<64).map { UInt8($0) }

    struct Schedule { var transcriptLength: Int; var th, c2h, h2c, sid: [UInt8] }
    static let xsalsa = Schedule(
        transcriptLength: 1317,
        th: h("e8a9357a0319002f759a4d5df620a19eb0fbff768dcc6c8bc84849873cf667a3"),
        c2h: h("afea628ff8dfee6ced745788bdbb4cb1c48dbff2af97f22b541065f1453b0371"),
        h2c: h("3488da3a8a385956b9436726cea0f21bcbf95c6948103764dfa02eafd6e8be94"),
        sid: h("a417b54ab5a8b016d2c6d4f7f403a402e5fcac1142fda34464a178bf7c9ca24a"))
    static let aes = Schedule(
        transcriptLength: 1456,
        th: h("a67ad68c0cc780eb187d22a8d7ddfb114f73f49841c328311e191ff37ca1b74e"),
        c2h: h("6f28fc5fbfa654376b9e644705592d2da5f381644889ae1061e62cda411a101d"),
        h2c: h("7590aafbb74da039b989ed53393a80d73bc487789abb505635e22059815cc0fb"),
        sid: h("2abba2c4cf8e956a2bccc12c23977e0f74c7c8302c8cd1cf677a65d5fdc9f90c"))

    /// The xsalsa schedule's client-to-host text frame, counter 5, carrying `{"id":"1","method":"status.get"}`.
    static let xsalsaFrameCounter5 = "pBe1SrWosBbSxtT3AgAAAAAAAAAAAAAFd8uPebn+NtaaCoUTuGBA8oaQALIoUP4cdSVpdEb4BCjGE5VQ4evDdlGgkPZci+QFhqn4BUSgyWfTMQrSyJwa7Yhmzv8gLEZdWPc39h9bFQop6OI4xhn01eSI"

    /// Python `gzip.compress(..., compresslevel=1, mtime=0)` of a 567-byte JSON reply.
    static let gzipReply = h("1f8b08000000000004ffab56ca4c51b252aa50d251cacf56b22a292a4dd5512a4a2d2ecd2951b2aa562a49ad00d24a1931a50606a9963939f9a3ac9112064ab53a4af1b9a92589a07450549a5792999bea094a2b454ab5b5000e0b160737020000")
    static let gzipReplyLength = 567

    /// A host's `e2ee_ready` for a client hello.
    static func ready(clientNonce: [UInt8] = clientNonce, hostKey: [UInt8] = bobPk, cipher: String? = nil,
                      extra: [String: Any] = [:], drop: String? = nil) -> String {
        var sel: [String: Any] = ["framing": 2, "payloadKinds": ["text", "binary"]]
        if let cipher { sel["cipher"] = cipher }
        var o: [String: Any] = ["type": "e2ee_ready", "v": 2, "desktopPublicKeyB64": Base64.encode(hostKey),
                                "clientNonceB64": Base64.encode(clientNonce), "desktopNonceB64": Base64.encode(hostNonce),
                                "selection": sel,
                                "context": ["protocol": "orca-mobile-e2ee", "initiator": "mobile", "responder": "desktop", "transport": "direct"]]
        for (k, v) in extra { o[k] = v }
        if let drop { o[drop] = nil }
        return JSONText.encode(o)
    }

    static func session(ciphers: [E2EECipher]? = nil) -> E2EEv2ClientSession {
        E2EEv2ClientSession(hostPublicKey: bobPk, ciphers: ciphers,
                            keyPair: .init(publicKey: alicePk, secretKey: aliceSk), clientNonce: clientNonce)
    }
}
