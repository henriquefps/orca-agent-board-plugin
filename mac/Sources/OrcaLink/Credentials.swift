import Foundation
#if canImport(Security)
import Security
#endif

/// What this client needs to reach one paired host. The device token is a secret with full workspace access
/// on that host: it lives only in the macOS Keychain (the Secret Service on Linux, `CredentialStore+SecretService.swift`)
/// and in memory, never in files, logs or defaults.
public struct HostCredential: Codable, Sendable, Equatable, CustomStringConvertible {
    /// The name this client gave the host (`pair --name`), also the Keychain account.
    public var name: String
    public var endpoint: String
    /// The host's pinned Curve25519 key; a host answering with any other key is refused.
    public var hostPublicKeyB64: String
    public var deviceToken: String
    public var pairedDeviceId: String?
    public var runtimeId: String?
    public var pairedAt: Date
    /// Whether the host advertised AES-256-GCM frames last time (`pairing.e2ee-v2-aes256gcm.v1`); a hint only,
    /// re-read from `status.get` on every connect.
    public var aes256Gcm: Bool?

    public init(name: String, endpoint: String, hostPublicKeyB64: String, deviceToken: String, pairedDeviceId: String? = nil,
                runtimeId: String? = nil, pairedAt: Date = Date(), aes256Gcm: Bool? = nil) {
        self.name = name; self.endpoint = endpoint; self.hostPublicKeyB64 = hostPublicKeyB64; self.deviceToken = deviceToken
        self.pairedDeviceId = pairedDeviceId; self.runtimeId = runtimeId; self.pairedAt = pairedAt; self.aes256Gcm = aes256Gcm
    }

    public init(name: String, offer: PairingOffer) {
        self.init(name: name, endpoint: offer.endpoint, hostPublicKeyB64: offer.publicKeyB64, deviceToken: offer.deviceToken,
                  pairedDeviceId: offer.pairedDeviceId)
    }

    public var description: String {
        "HostCredential(name: \(name), endpoint: \(endpoint), hostKey: \(Redact.fingerprint(hostPublicKeyB64)), deviceToken: \(Redact.secret(deviceToken)), device: \(pairedDeviceId ?? "-"), runtime: \(runtimeId ?? "-"))"
    }
}

#if canImport(Security)
public enum CredentialStoreError: Error, CustomStringConvertible {
    case keychain(OSStatus, String)
    case notFound(String)
    case corrupt(String)
    public var description: String {
        switch self {
        case .keychain(let s, let what):
            let msg = (SecCopyErrorMessageString(s, nil) as String?) ?? "OSStatus \(s)"
            return "Keychain \(what) failed: \(msg)"
        case .notFound(let name): return "No paired host named \"\(name)\" in the Keychain. Pair it first."
        case .corrupt(let name): return "The Keychain item for \"\(name)\" is unreadable."
        }
    }
}

/// One generic-password item per host: service `dev.hfps.agent-board.link`, account = host name, data = the
/// credential as JSON. Items are this-device-only (never synced to iCloud).
public struct CredentialStore: Sendable {
    public static let defaultService = "dev.hfps.agent-board.link"
    public let service: String
    public init(service: String = CredentialStore.defaultService) { self.service = service }

    private func base(_ name: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let name { q[kSecAttrAccount as String] = name }
        return q
    }

    public func save(_ c: HostCredential) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .millisecondsSince1970
        try put(try enc.encode(c), account: c.name, label: "Orca Agents link: \(c.name)", kind: "Orca paired-device credential (OrcaLink)")
    }

    private func put(_ data: Data, account: String, label: String, kind: String) throws {
        let update: [String: Any] = [kSecValueData as String: data, kSecAttrLabel as String: label]
        var status = SecItemUpdate(base(account) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = base(account).merging(update) { $1 }
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecAttrDescription as String] = kind
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw CredentialStoreError.keychain(status, "save") }
    }

    public func load(_ name: String) throws -> HostCredential {
        guard let data = try get(name) else { throw CredentialStoreError.notFound(name) }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .millisecondsSince1970
        guard let c = try? dec.decode(HostCredential.self, from: data) else { throw CredentialStoreError.corrupt(name) }
        return c
    }

    private func get(_ account: String) throws -> Data? {
        var q = base(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw CredentialStoreError.keychain(status, "read") }
        return data
    }

    /// Another secret as text in this store's service (the phone board's Web Push key): `account` names it.
    public func saveText(_ text: String, account: String, label: String) throws {
        try put(Data(text.utf8), account: account, label: label, kind: "Orca Agents key")
    }

    /// The text saved under `account`, or nil when there is none.
    public func loadText(account: String) throws -> String? {
        try get(account).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Host names, without reading any secret.
    public func names() throws -> [String] {
        var q = base()
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = out as? [[String: Any]] else { throw CredentialStoreError.keychain(status, "list") }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }

    /// Deletes the item and adds it again with the same data, so it belongs to the app as it is signed now. A
    /// Keychain item made by a build without a Team ID is pinned to that build's code hash, and every new build asks
    /// for access; re-created by a team-signed build it is pinned to the team, and later builds read it silently.
    public func recreate(_ c: HostCredential) throws {
        try delete(c.name)
        do { try save(c) } catch { try save(c) }
    }

    public func delete(_ name: String) throws {
        let status = SecItemDelete(base(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CredentialStoreError.keychain(status, "delete") }
    }
}
#endif
