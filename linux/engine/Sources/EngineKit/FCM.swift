import AgentBoardLink
import Crypto
import CryptoExtras
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OrcaLink

// Firebase Cloud Messaging's HTTP v1 API, for the Android app's notifications (Android.swift, docs/phone.md "The Android
// app"). A service account (the Secret Service) signs an RS256 JWT for a short OAuth token; each message is one opaque
// `data` field, already encrypted for its phone. Logs never carry tokens, addresses or payloads.

/// The parts of a Firebase service account's JSON key that sending needs.
public struct FCMAccount: Sendable {
    public var project: String
    public var email: String
    public var tokenURL: URL
    let key: _RSA.Signing.PrivateKey

    /// nil when `json` is no service account key with an https token address (`local`: the demo's fake one, on 127.0.0.1).
    public init?(json: Data, local: Bool = false) {
        struct File: Decodable { var project_id: String; var client_email: String; var private_key: String; var token_uri: String }
        guard let f = try? JSONDecoder().decode(File.self, from: json), let url = URL(string: f.token_uri),
              url.scheme == "https" || (local && url.host == "127.0.0.1"),
              f.project_id.range(of: #"^[a-z0-9:.-]+$"#, options: .regularExpression) != nil, !f.client_email.isEmpty,
              let key = try? _RSA.Signing.PrivateKey(pemRepresentation: f.private_key) else { return nil }
        project = f.project_id; email = f.client_email; tokenURL = url; self.key = key
    }

    static let account = "fcm"

    /// The engine's copy, in the Secret Service beside the Web Push key; nil when none was given.
    static func load() throws -> FCMAccount? {
        #if canImport(Security)
        return nil // The phone's board runs on Linux only.
        #else
        return try CredentialStore(service: PushKeys.service).loadText(account: account).flatMap { FCMAccount(json: Data($0.utf8)) }
        #endif
    }

    static func save(_ json: Data) throws {
        #if !canImport(Security)
        try CredentialStore(service: PushKeys.service).saveText(String(decoding: json, as: UTF8.self), account: account,
                                                                label: "Orca Agents phone notifications (Firebase service account)")
        #endif
    }

    /// The JWT Google trades for an OAuth token (RFC 7523).
    func assertion(now: Date) throws -> String {
        func part(_ o: [String: Any]) throws -> String { Base64URL.encode(try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) }
        let at = Int(now.timeIntervalSince1970)
        let input = try part(["alg": "RS256", "typ": "JWT"]) + "."
            + part(["iss": email, "scope": "https://www.googleapis.com/auth/firebase.messaging", "aud": tokenURL.absoluteString, "iat": at, "exp": at + 3600])
        return input + "." + Base64URL.encode(try key.signature(for: SHA256.hash(data: Data(input.utf8)), padding: .insecurePKCS1v1_5).rawRepresentation)
    }
}

/// One HTTP exchange; nil when the server was not reached.
public protocol FCMTransport: Sendable {
    func send(_ request: URLRequest) async -> (status: Int, body: Data)?
}

extension URLSessionPushTransport: FCMTransport {
    public func send(_ request: URLRequest) async -> (status: Int, body: Data)? {
        guard let (d, r) = try? await session.data(for: request), let h = r as? HTTPURLResponse else { return nil }
        return (h.statusCode, d)
    }
}

public enum FCMResult: Equatable, Sendable {
    case sent
    /// The app was removed or its installation ID replaced: the phone's registration goes.
    case gone
    case failed(String)
}

@MainActor
public final class FCMSender {
    let account: FCMAccount
    let transport: FCMTransport
    /// `https://fcm.googleapis.com` (the demo's fake one, and the tests').
    let base: String
    private var token: (value: String, until: Date)?

    public init(account: FCMAccount, transport: FCMTransport = URLSessionPushTransport(), base: String = "https://fcm.googleapis.com") {
        self.account = account; self.transport = transport; self.base = base
    }

    /// Sends `payload` (ciphertext, base64url) to one phone. `high`: wakes a dozing phone; only for what it shows.
    /// `collapse`: a newer message with that key takes the place of one not delivered yet.
    public func send(_ payload: String, to fid: String, high: Bool, ttl: Int, collapse: String? = nil, now: Date = Date()) async -> FCMResult {
        var android = ["priority": high ? "HIGH" : "NORMAL", "ttl": "\(ttl)s"]
        android["collapse_key"] = collapse
        for fresh in [false, true] {
            guard let bearer = await bearer(fresh: fresh, now: now) else { return .failed("no access token") }
            var r = URLRequest(url: URL(string: "\(base)/v1/projects/\(account.project)/messages:send")!)
            r.httpMethod = "POST"
            r.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: ["message": [
                "fid": fid, "data": ["p": payload], "android": android]])
            guard let (status, body) = await transport.send(r) else { return .failed("not reached") }
            if (200..<300).contains(status) { return .sent }
            if status == 401, !fresh { continue }
            return Self.unregistered(status, body) ? .gone : .failed("HTTP \(status)")
        }
        return .failed("HTTP 401")
    }

    /// FCM's `UNREGISTERED` detail on a 404 (a wrong project answers 404 too, without it: no phone is dropped for that).
    static func unregistered(_ status: Int, _ body: Data) -> Bool {
        guard status == 404, let e = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any] else { return false }
        return (e["details"] as? [[String: Any]] ?? []).contains { $0["errorCode"] as? String == "UNREGISTERED" }
    }

    private func bearer(fresh: Bool, now: Date) async -> String? {
        if !fresh, let t = token, t.until > now { return t.value }
        guard let jwt = try? account.assertion(now: now) else { return nil }
        var r = URLRequest(url: account.tokenURL)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=\(jwt)".utf8)
        struct Answer: Decodable { var access_token: String; var expires_in: Double }
        guard let (status, body) = await transport.send(r), status == 200, let a = try? JSONDecoder().decode(Answer.self, from: body) else { return nil }
        token = (a.access_token, now.addingTimeInterval(a.expires_in - 300))
        return a.access_token
    }
}
