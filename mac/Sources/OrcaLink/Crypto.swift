#if canImport(CryptoKit)
import Clibsodium
import CryptoKit
#else
import CSodium // the system libsodium
import Crypto
#endif
import Foundation

/// The primitives Orca's paired E2EE uses. CryptoKit (swift-crypto on Linux, the same API) covers X25519 keys, SHA-256, HKDF and AES-256-GCM;
/// NaCl's `box.before` (X25519 + HSalsa20) and XSalsa20-Poly1305 `secretbox` come from libsodium, which
/// is byte-compatible with the tweetnacl the hosts use.
enum E2EECrypto {
    private static let ready: Bool = { sodium_init() >= 0 }()

    struct KeyPair {
        var publicKey: [UInt8]
        var secretKey: [UInt8]
        static func generate() -> KeyPair {
            let k = Curve25519.KeyAgreement.PrivateKey()
            return KeyPair(publicKey: [UInt8](k.publicKey.rawRepresentation), secretKey: [UInt8](k.rawRepresentation))
        }
    }

    /// NaCl `crypto_box_beforenm`: HSalsa20 over the X25519 shared point. This is the "shared secret"
    /// Orca's v2 key schedule starts from (tweetnacl `box.before`).
    static func boxBeforeNM(peerPublicKey: [UInt8], secretKey: [UInt8]) -> [UInt8]? {
        precondition(ready, "libsodium failed to initialise")
        guard peerPublicKey.count == 32, secretKey.count == 32 else { return nil }
        var k = [UInt8](repeating: 0, count: 32)
        let rc = crypto_box_beforenm(&k, peerPublicKey, secretKey)
        return rc == 0 ? k : nil
    }

    /// NaCl `secretbox` (MAC ‖ ciphertext), the layout tweetnacl's `secretbox` returns.
    static func secretboxSeal(_ message: [UInt8], nonce: [UInt8], key: [UInt8]) -> [UInt8] {
        precondition(ready && nonce.count == 24 && key.count == 32)
        var out = [UInt8](repeating: 0, count: message.count + 16)
        _ = crypto_secretbox_easy(&out, message, UInt64(message.count), nonce, key)
        return out
    }

    static func secretboxOpen(_ box: [UInt8], nonce: [UInt8], key: [UInt8]) -> [UInt8]? {
        precondition(ready)
        guard box.count >= 16, nonce.count == 24, key.count == 32 else { return nil }
        var out = [UInt8](repeating: 0, count: box.count - 16)
        let rc = crypto_secretbox_open_easy(&out, box, UInt64(box.count), nonce, key)
        return rc == 0 ? out : nil
    }

    /// AES-256-GCM in Orca's layout: IV(12) ‖ tag(16) ‖ ciphertext.
    static func aesGcmSeal(_ message: [UInt8], iv: [UInt8], key: [UInt8], aad: [UInt8]) throws -> [UInt8] {
        let box = try AES.GCM.seal(message, using: SymmetricKey(data: key), nonce: AES.GCM.Nonce(data: iv), authenticating: aad)
        return iv + [UInt8](box.tag) + [UInt8](box.ciphertext)
    }

    static func aesGcmOpen(_ frame: [UInt8], iv: [UInt8], key: [UInt8], aad: [UInt8]) -> [UInt8]? {
        guard frame.count >= 28, let nonce = try? AES.GCM.Nonce(data: iv) else { return nil }
        let tag = frame[12..<28], ct = frame[28...]
        guard let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: tag),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: aad) else { return nil }
        return [UInt8](plain)
    }

    static func sha256(_ bytes: [UInt8]) -> [UInt8] { [UInt8](SHA256.hash(data: bytes)) }

    static func hkdfSHA256(ikm: [UInt8], salt: [UInt8], info: [UInt8], length: Int) -> [UInt8] {
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: ikm), salt: salt, info: info, outputByteCount: length)
        return key.withUnsafeBytes { [UInt8]($0) }
    }
}
