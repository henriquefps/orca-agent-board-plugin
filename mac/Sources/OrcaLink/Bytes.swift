import Foundation

/// Byte helpers shared by the handshake and the frame codec.
enum Bytes {
    static func utf8(_ s: String) -> [UInt8] { Array(s.utf8) }

    static func uint32BE(_ v: UInt32) -> [UInt8] {
        [UInt8(v >> 24 & 0xff), UInt8(v >> 16 & 0xff), UInt8(v >> 8 & 0xff), UInt8(v & 0xff)]
    }

    static func uint64BE(_ v: UInt64) -> [UInt8] {
        (0..<8).map { UInt8(v >> (56 - 8 * UInt64($0)) & 0xff) }
    }

    /// Compares without an early exit, for MACs, nonces and headers.
    static func constantTimeEqual(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in a.indices { diff |= a[i] ^ b[i] }
        return diff == 0
    }

    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    static func fromHex(_ s: String) -> [UInt8]? {
        let chars = Array(s.utf8)
        guard chars.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let hi = nibble(chars[i]), let lo = nibble(chars[i + 1]) else { return nil }
            out.append(hi << 4 | lo)
            i += 2
        }
        return out
    }

    private static func nibble(_ c: UInt8) -> UInt8? {
        switch c {
        case 48...57: return c - 48
        case 97...102: return c - 87
        case 65...70: return c - 55
        default: return nil
        }
    }

    static func randomBytes(_ n: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: n)
        #if canImport(Security)
        let status = SecRandomCopyBytes(kSecRandomDefault, n, &out)
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed")
        #else
        var rng = SystemRandomNumberGenerator() // getrandom(2)
        for i in out.indices { out[i] = rng.next() }
        #endif
        return out
    }
}

/// Standard base64 (with padding), as Orca's E2EE layer writes it.
enum Base64 {
    static func encode(_ bytes: [UInt8]) -> String { Data(bytes).base64EncodedString() }

    /// Decodes only the canonical spelling: the one `encode` would write back. Orca refuses aliases
    /// (stray bits, missing padding) the same way, so a frame has exactly one valid text form.
    static func decodeCanonical(_ s: String, length: Int? = nil) -> [UInt8]? {
        guard let data = Data(base64Encoded: s) else { return nil }
        let bytes = [UInt8](data)
        if let length, bytes.count != length { return nil }
        return encode(bytes) == s ? bytes : nil
    }

    /// A pairing code's base64url payload as standard, padded base64 (Orca's `normalizePairingBase64`).
    static func normalizeURLSafe(_ s: String) -> String? {
        guard !s.isEmpty, s.utf8.count <= PairingLimits.codeMaxCharacters else { return nil }
        // ^[A-Za-z0-9+/_-]+={0,2}$
        var body = Substring(s)
        var padding = 0
        while body.hasSuffix("=") { body = body.dropLast(); padding += 1 }
        guard padding <= 2, !body.isEmpty else { return nil }
        for c in body.utf8 {
            let ok = (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 43 || c == 47 || c == 95 || c == 45
            if !ok { return nil }
        }
        var std = String(body).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        if std.count % 4 == 1 { return nil }
        while std.count % 4 != 0 { std += "=" }
        return std
    }

    /// Lenient decode for pairing payloads: saved codes may carry unused trailing bits.
    static func decodeLenient(_ s: String) -> [UInt8]? {
        if let d = Data(base64Encoded: s) { return [UInt8](d) }
        return Data(base64Encoded: s, options: .ignoreUnknownCharacters).map { [UInt8]($0) }
    }
}
