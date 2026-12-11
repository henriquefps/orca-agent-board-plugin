import Foundation
import Testing
@testable import OrcaLink

@Suite struct CryptoTests {
    @Test func boxBeforeNMMatchesNaClFirstKey() {
        #expect(E2EECrypto.boxBeforeNM(peerPublicKey: V.bobPk, secretKey: V.aliceSk) == V.firstKey)
        // Both sides agree.
        #expect(E2EECrypto.boxBeforeNM(peerPublicKey: V.alicePk, secretKey: V.bobSk) == V.firstKey)
    }

    @Test func secretboxMatchesNaClVector() {
        #expect(E2EECrypto.secretboxSeal(V.secretboxMessage, nonce: V.secretboxNonce, key: V.firstKey) == V.secretboxBox)
        #expect(E2EECrypto.secretboxOpen(V.secretboxBox, nonce: V.secretboxNonce, key: V.firstKey) == V.secretboxMessage)
        var tampered = V.secretboxBox
        tampered[20] ^= 1
        #expect(E2EECrypto.secretboxOpen(tampered, nonce: V.secretboxNonce, key: V.firstKey) == nil)
        #expect(E2EECrypto.secretboxOpen([1, 2, 3], nonce: V.secretboxNonce, key: V.firstKey) == nil)
    }

    @Test func hkdfMatchesRFC5869Case1() {
        let okm = E2EECrypto.hkdfSHA256(ikm: [UInt8](repeating: 0x0b, count: 22), salt: V.h("000102030405060708090a0b0c"),
                                        info: V.h("f0f1f2f3f4f5f6f7f8f9"), length: 42)
        #expect(Bytes.hex(okm) == "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865")
    }

    @Test func aesGcmMatchesSpecTestCase14InOrcaLayout() throws {
        let key = [UInt8](repeating: 0, count: 32), iv = [UInt8](repeating: 0, count: 12)
        let frame = try E2EECrypto.aesGcmSeal([UInt8](repeating: 0, count: 16), iv: iv, key: key, aad: [])
        // IV ‖ tag ‖ ciphertext.
        #expect(Bytes.hex(Array(frame[12..<28])) == "d0d1c8a799996bf0265b98b5d48ab919")
        #expect(Bytes.hex(Array(frame[28...])) == "cea7403d4d606b6e074ec5d3baf39d18")
        #expect(E2EECrypto.aesGcmOpen(frame, iv: iv, key: key, aad: []) == [UInt8](repeating: 0, count: 16))
        #expect(E2EECrypto.aesGcmOpen(frame, iv: iv, key: key, aad: [1]) == nil)
    }

    @Test func keySchedulesMatchIndependentPort() {
        for (ciphers, selected, want) in [(nil, nil, V.xsalsa), ([E2EECipher.aes256Gcm, .xsalsa20Poly1305], E2EECipher.aes256Gcm, V.aes)] {
            let rec = E2EEHandshakeRecord(clientPublicKey: V.alicePk, clientNonce: V.clientNonce, offeredCiphers: ciphers,
                                          helloContext: .init(), hostPublicKey: V.bobPk, hostNonce: V.hostNonce,
                                          selectedCipher: selected, readyContext: .init())
            let t = rec.transcript()
            #expect(t.count == want.transcriptLength)
            let s = E2EEKeySchedule.derive(sharedSecret: V.firstKey, transcript: t, clientNonce: V.clientNonce, hostNonce: V.hostNonce)
            #expect(s.transcriptHash == want.th)
            #expect(s.clientToHostKey == want.c2h)
            #expect(s.hostToClientKey == want.h2c)
            #expect(s.sessionId == want.sid)
        }
    }

    @Test func xsalsaFrameMatchesIndependentPort() throws {
        let payload = Bytes.utf8(#"{"id":"1","method":"status.get"}"#)
        let frame = try E2EEFrame.seal(payload, key: V.xsalsa.c2h, sessionId: V.xsalsa.sid, direction: .clientToHost,
                                       kind: .text, counter: 5, cipher: .xsalsa20Poly1305)
        #expect(Base64.encode(frame) == V.xsalsaFrameCounter5)
        #expect(E2EEFrame.open(frame, key: V.xsalsa.c2h, sessionId: V.xsalsa.sid, direction: .clientToHost, kind: .text,
                               expectedCounter: 5, cipher: .xsalsa20Poly1305) == payload)
    }

    @Test func frameLayoutNonceAndIV() {
        let sid = (0..<32).map { UInt8($0) }
        let n = E2EEFrame.nonce(sessionId: sid, direction: .hostToClient, kind: .binary, counter: 0x0102)
        #expect(n.count == 24 && Array(n[0..<12]) == Array(sid[0..<12]) && Array(n[12..<16]) == [2, 1, 1, 0] && Array(n[16...]) == [0, 0, 0, 0, 0, 0, 1, 2])
        let iv = E2EEFrame.aesIV(sessionId: sid, direction: .hostToClient, kind: .binary, counter: 7)
        #expect(iv == [0, 1, 2, 3, 0, 0, 0, 0, 0, 0, 0, 7])
        let head = E2EEFrame.header(sessionId: sid, direction: .clientToHost, kind: .text, counter: 1)
        #expect(head.count == E2EEFrame.headerLength && head[32] == 0 && head[33] == 0 && head.last == 1)
    }

    @Test(arguments: E2EECipher.allCases) func framesRejectWrongCounterDirectionKindAndTampering(_ cipher: E2EECipher) throws {
        let key = V.xsalsa.h2c, sid = V.xsalsa.sid, p = Bytes.utf8("hello")
        let f = try E2EEFrame.seal(p, key: key, sessionId: sid, direction: .hostToClient, kind: .text, counter: 3, cipher: cipher)
        #expect(E2EEFrame.open(f, key: key, sessionId: sid, direction: .hostToClient, kind: .text, expectedCounter: 3, cipher: cipher) == p)
        #expect(E2EEFrame.open(f, key: key, sessionId: sid, direction: .hostToClient, kind: .text, expectedCounter: 4, cipher: cipher) == nil)
        #expect(E2EEFrame.open(f, key: key, sessionId: sid, direction: .clientToHost, kind: .text, expectedCounter: 3, cipher: cipher) == nil)
        #expect(E2EEFrame.open(f, key: key, sessionId: sid, direction: .hostToClient, kind: .binary, expectedCounter: 3, cipher: cipher) == nil)
        var t = f
        t[t.count - 1] ^= 0x80
        #expect(E2EEFrame.open(t, key: key, sessionId: sid, direction: .hostToClient, kind: .text, expectedCounter: 3, cipher: cipher) == nil)
        #expect(E2EEFrame.open(Array(f.prefix(20)), key: key, sessionId: sid, direction: .hostToClient, kind: .text, expectedCounter: 3, cipher: cipher) == nil)
    }

    @Test func base64CanonicalOnly() {
        #expect(Base64.decodeCanonical("AAEC") == [0, 1, 2])
        #expect(Base64.decodeCanonical("AAE=") == [0, 1])
        #expect(Base64.decodeCanonical("AAF=") == nil) // stray bits
        #expect(Base64.decodeCanonical("AAE") == nil) // no padding
        #expect(Base64.decodeCanonical("AAEC", length: 4) == nil)
    }
}
