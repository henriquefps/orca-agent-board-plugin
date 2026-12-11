import Foundation
import Testing
@testable import OrcaLink

/// The client session against a simulated host built from the same vectors.
@Suite struct E2EESessionTests {
    @Test func helloHasExactlyOrcasFields() {
        let s = V.session()
        let hello = JSONText.decodeObject(s.helloText())!
        #expect(Set(hello.keys) == ["type", "v", "clientPublicKeyB64", "clientNonceB64", "capabilities", "context"])
        #expect(hello["clientPublicKeyB64"] as? String == Base64.encode(V.alicePk))
        let caps = hello["capabilities"] as! [String: Any]
        #expect(Set(caps.keys) == ["framing", "payloadKinds"]) // no cipher list unless offered
        let offered = JSONText.decodeObject(V.session(ciphers: [.aes256Gcm, .xsalsa20Poly1305]).helloText())!
        #expect((offered["capabilities"] as! [String: Any])["ciphers"] as? [String] == ["aes-256-gcm", "xsalsa20-poly1305"])
    }

    @Test func acceptsReadyAndDerivesTheVectorSchedule() throws {
        let s = V.session()
        try s.acceptReady(V.ready())
        #expect(s.cipher == .xsalsa20Poly1305)
        #expect(s.schedule?.clientToHostKey == V.xsalsa.c2h && s.schedule?.sessionId == V.xsalsa.sid)
        #expect(s.transcriptHashB64 == Base64.encode(V.xsalsa.th))

        let a = V.session(ciphers: [.aes256Gcm, .xsalsa20Poly1305])
        try a.acceptReady(V.ready(cipher: "aes-256-gcm"))
        #expect(a.cipher == .aes256Gcm && a.schedule?.hostToClientKey == V.aes.h2c)
    }

    @Test func refusesAWrongHostKey() {
        let s = V.session()
        #expect(throws: E2EEError.hostKeyMismatch) { try s.acceptReady(V.ready(hostKey: V.alicePk)) }
    }

    @Test func refusesMalformedReadies() {
        let cases: [String] = [
            V.ready(clientNonce: V.hostNonce),          // nonce not echoed
            V.ready(extra: ["unexpected": 1]),          // extra field
            V.ready(drop: "selection"),                 // missing field
            V.ready(cipher: "aes-256-gcm"),             // selected a cipher that was not offered
            V.ready(extra: ["v": 3]),
            V.ready(extra: ["context": ["protocol": "x", "initiator": "mobile", "responder": "desktop", "transport": "direct"]]),
            "not json",
        ]
        for c in cases {
            let s = V.session()
            #expect(throws: E2EEError.self) { try s.acceptReady(c) }
            #expect(!s.isReady)
        }
        let offered = V.session(ciphers: [.xsalsa20Poly1305])
        #expect(throws: E2EEError.self) { try offered.acceptReady(V.ready(cipher: "aes-256-gcm")) }
    }

    @Test(arguments: [false, true]) func roundTripsWithTheHostAndRejectsReplays(_ aes: Bool) throws {
        let s = aes ? V.session(ciphers: [.aes256Gcm, .xsalsa20Poly1305]) : V.session()
        try s.acceptReady(V.ready(cipher: aes ? "aes-256-gcm" : nil))
        let k = aes ? V.aes : V.xsalsa
        let cipher: E2EECipher = aes ? .aes256Gcm : .xsalsa20Poly1305

        // Client → host: the host opens counters 0, 1 in order.
        let f0 = try s.sealText("first"), f1 = try s.sealText("second")
        func hostOpen(_ b64: String, _ n: UInt64) -> String? {
            E2EEFrame.open(Base64.decodeCanonical(b64)!, key: k.c2h, sessionId: k.sid, direction: .clientToHost, kind: .text,
                           expectedCounter: n, cipher: cipher).map { String(decoding: $0, as: UTF8.self) }
        }
        #expect(hostOpen(f0, 0) == "first" && hostOpen(f1, 1) == "second")

        // Host → client: text then binary share one counter.
        func hostSeal(_ p: [UInt8], _ kind: FramePayloadKind, _ n: UInt64) throws -> [UInt8] {
            try E2EEFrame.seal(p, key: k.h2c, sessionId: k.sid, direction: .hostToClient, kind: kind, counter: n, cipher: cipher)
        }
        let t0 = Base64.encode(try hostSeal(Bytes.utf8("reply"), .text, 0))
        #expect(s.openText(t0) == "reply")
        #expect(s.openText(t0) == nil) // replayed: counter has moved on
        #expect(s.openBinary(try hostSeal([1, 2, 3], .binary, 1)) == [1, 2, 3])
        // A client frame reflected back is refused (wrong direction and key).
        #expect(s.openText(f0) == nil)
    }

    @Test func authFrameAndReplyClassification() throws {
        let s = V.session()
        try s.acceptReady(V.ready())
        let sealed = try s.sealTokenAuth(deviceToken: "t0k3n-for-tests", clientCapabilities: ["a.v1"])
        let plain = E2EEFrame.open(Base64.decodeCanonical(sealed)!, key: V.xsalsa.c2h, sessionId: V.xsalsa.sid,
                                   direction: .clientToHost, kind: .text, expectedCounter: 0, cipher: .xsalsa20Poly1305)!
        let auth = JSONText.decodeObject(String(decoding: plain, as: UTF8.self))!
        #expect(auth["type"] as? String == "e2ee_auth" && JSONText.int(auth["v"]) == 2)
        #expect(auth["transcriptHashB64"] as? String == Base64.encode(V.xsalsa.th))
        #expect(auth["clientCapabilities"] as? [String] == ["a.v1"])

        let th = Base64.encode(V.xsalsa.th)
        try s.classifyAuthReply(JSONText.encode(["type": "e2ee_authenticated", "v": 2, "transcriptHashB64": th]))
        #expect(throws: E2EEError.authRejected(code: nil)) {
            try s.classifyAuthReply(JSONText.encode(["type": "e2ee_authenticated", "v": 2, "transcriptHashB64": "other"]))
        }
        #expect(throws: E2EEError.authRejected(code: "unauthorized")) {
            try s.classifyAuthReply(JSONText.encode(["type": "e2ee_error", "error": ["code": "unauthorized"]]))
        }
        #expect(throws: E2EEError.invalidAuthReply) { try s.classifyAuthReply("{") }
    }

    @Test func sealingBeforeReadyFails() {
        #expect(throws: E2EEError.notReady) { try V.session().sealText("x") }
    }
}
