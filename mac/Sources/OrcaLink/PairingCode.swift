import Foundation

enum PairingLimits {
    static let codeMaxCharacters = 128 * 1024
    static let inputMaxCharacters = codeMaxCharacters + 1024
    static let endpointMaxCharacters = 16 * 1024
    static let deviceTokenMaxCharacters = 64 * 1024
    static let publicKeyMaxCharacters = 4 * 1024
}

public enum PairingCodeError: Error, Equatable, CustomStringConvertible {
    case empty, tooLong, notAPairingLink, badEncoding, badJSON
    case unsupportedVersion(Int?)
    case missingField(String)
    case badField(String)
    case mobileOnly

    public var description: String {
        switch self {
        case .empty: return "The pairing code is empty."
        case .tooLong: return "The pairing code is too long."
        case .notAPairingLink: return "Expected an orca://pair?code=… link or a bare pairing code."
        case .badEncoding: return "The pairing code is not valid base64url."
        case .badJSON: return "The pairing code does not hold a pairing offer."
        case .unsupportedVersion(let v): return "Unsupported pairing offer version \(v.map(String.init) ?? "none") (this client reads v2)."
        case .missingField(let f): return "The pairing offer has no \(f)."
        case .badField(let f): return "The pairing offer's \(f) is invalid."
        case .mobileOnly: return "This link grants mobile-only access. Run `orca pair` without --mobile on the host."
        }
    }
}

/// What an `orca://pair?code=…` link carries (Orca's pairing offer v2). Unknown fields are ignored, as Orca's
/// own schema strips them, so a newer host's extra fields don't break parsing.
public struct PairingOffer: Sendable, Equatable, CustomStringConvertible {
    public var endpoint: String
    /// Secret: the one-time access token. Never print it; `description` redacts it.
    public var deviceToken: String
    /// The host's pinned Curve25519 public key (standard base64, 32 bytes).
    public var publicKeyB64: String
    public var pairedDeviceId: String?
    /// `runtime` (another Orca or a client like this one) or `mobile`; absent on older hosts.
    public var scope: String?
    public var hasRelay: Bool

    public var description: String {
        "PairingOffer(endpoint: \(endpoint), deviceToken: \(Redact.secret(deviceToken)), publicKey: \(Redact.fingerprint(publicKeyB64)), scope: \(scope ?? "-"))"
    }

    public static let version = 2

    /// Parses a deep link (`orca://pair?code=…` or `orca://pair#…`) or the bare base64url payload.
    public static func parse(_ input: String) throws -> PairingOffer {
        if input.count > PairingLimits.inputMaxCharacters { throw PairingCodeError.tooLong }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw PairingCodeError.empty }
        let code: String
        if trimmed.lowercased().hasPrefix("orca://") {
            guard let c = extractCode(fromLink: trimmed) else { throw PairingCodeError.notAPairingLink }
            code = c
        } else {
            code = trimmed
        }
        guard let std = Base64.normalizeURLSafe(code), let bytes = Base64.decodeLenient(std) else {
            throw PairingCodeError.badEncoding
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: Data(bytes))) as? [String: Any] else {
            throw PairingCodeError.badJSON
        }
        return try fromJSON(obj)
    }

    static func extractCode(fromLink link: String) -> String? {
        guard let comps = URLComponents(string: link), comps.scheme?.lowercased() == "orca",
              comps.host == "pair", comps.path.isEmpty || comps.path == "/" else { return nil }
        if let c = comps.queryItems?.first(where: { $0.name == "code" })?.value, !c.isEmpty { return c }
        if let f = comps.fragment, !f.isEmpty { return f }
        return nil
    }

    static func fromJSON(_ o: [String: Any]) throws -> PairingOffer {
        let v = (o["v"] as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.intValue }
        guard v == version else { throw PairingCodeError.unsupportedVersion(v) }
        func str(_ k: String, max: Int, required: Bool = true) throws -> String? {
            guard let raw = o[k], !(raw is NSNull) else {
                if required { throw PairingCodeError.missingField(k) }
                return nil
            }
            guard let s = raw as? String, !s.isEmpty, s.count <= max else { throw PairingCodeError.badField(k) }
            return s
        }
        let endpoint = try str("endpoint", max: PairingLimits.endpointMaxCharacters)!
        let token = try str("deviceToken", max: PairingLimits.deviceTokenMaxCharacters)!
        let key = try str("publicKeyB64", max: PairingLimits.publicKeyMaxCharacters)!
        let paired = try str("pairedDeviceId", max: 128, required: false)
        let scope = try str("scope", max: 32, required: false)
        if let scope, scope != "mobile", scope != "runtime" { throw PairingCodeError.badField("scope") }
        // The key must be a 32-byte Curve25519 public key (Orca reads it leniently, so do we, then pin it).
        guard let k = Base64.decodeLenient(key), k.count == 32 else { throw PairingCodeError.badField("publicKeyB64") }
        guard let url = URL(string: endpoint), let s = url.scheme?.lowercased(), s == "ws" || s == "wss", url.host != nil else {
            throw PairingCodeError.badField("endpoint")
        }
        return PairingOffer(endpoint: endpoint, deviceToken: token, publicKeyB64: key, pairedDeviceId: paired,
                            scope: scope, hasRelay: o["relay"] != nil && !(o["relay"] is NSNull))
    }

    /// The offer as Orca encodes it (`orca://pair?code=<base64url JSON>`), for tests and round trips.
    public func encoded() -> String {
        var o: [String: Any] = ["v": Self.version, "endpoint": endpoint, "deviceToken": deviceToken, "publicKeyB64": publicKeyB64]
        if let pairedDeviceId { o["pairedDeviceId"] = pairedDeviceId }
        if let scope { o["scope"] = scope }
        let data = (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "orca://pair?code=\(b64)"
    }
}

/// Redaction for everything OrcaLink prints or logs.
public enum Redact {
    /// A secret as its length only.
    public static func secret(_ s: String) -> String { s.isEmpty ? "<empty>" : "<redacted \(s.count) chars>" }

    /// A short, non-secret fingerprint of a public value (a host key), for telling hosts apart in output.
    public static func fingerprint(_ s: String) -> String {
        s.count <= 10 ? s : "\(s.prefix(6))…\(s.suffix(4))"
    }

    /// The first `words` words of a text, then the count of characters left out.
    public static func firstWords(_ s: String, _ words: Int = 4) -> String {
        let parts = s.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })
        if parts.count <= words { return s.count > 40 ? "\(s.prefix(40))…" : s }
        let head = parts.prefix(words).joined(separator: " ")
        return "\(head) …[\(max(0, s.count - head.count)) chars]"
    }

    /// Removes anything token-shaped from a string that may come from the wire (an error message).
    public static func scrub(_ s: String, secrets: [String]) -> String {
        var out = s
        for secret in secrets where secret.count >= 8 { out = out.replacingOccurrences(of: secret, with: "<redacted>") }
        return out
    }
}
