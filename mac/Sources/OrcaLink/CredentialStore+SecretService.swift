#if !canImport(Security)
import CLibSecret
import Foundation

public enum CredentialStoreError: Error, CustomStringConvertible {
    /// The Secret Service could not be reached or refused a call: `what` failed with `message`.
    case secretService(String, String)
    case notFound(String)
    case corrupt(String)
    public var description: String {
        switch self {
        case .secretService(let what, let message): return "Secret Service \(what) failed: \(message)"
        case .notFound(let name): return "No paired host named \"\(name)\" in the Secret Service. Pair it first."
        case .corrupt(let name): return "The Secret Service item for \"\(name)\" is unreadable."
        }
    }
}

/// Linux: one Secret Service item per host (gnome-keyring or KWallet, whichever owns `org.freedesktop.secrets` on the
/// session bus), in the default collection. Schema `dev.hfps.agent-board.link`, attributes `service` (the store's
/// service, `dev.hfps.agent-board.link`) and `account` (host name), label `Agent Board link: <name>`, secret = the
/// credential as JSON. Only the Secret Service over D-Bus is used: without a session bus it fails, never falling
/// back to a file (libsecret's file backend is never reached because `SecretService` is called directly).
public struct CredentialStore: Sendable {
    public static let defaultService = "dev.hfps.agent-board.link"
    public static let schemaName = "dev.hfps.agent-board.link"
    public let service: String
    public init(service: String = CredentialStore.defaultService) { self.service = service }

    private static let schema: OpaquePointer = {
        let names = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, nil)
        defer { g_hash_table_unref(names) }
        // The value is the attribute type, SECRET_SCHEMA_ATTRIBUTE_STRING (0).
        g_hash_table_insert(names, g_strdup("service"), nil)
        g_hash_table_insert(names, g_strdup("account"), nil)
        return OpaquePointer(secret_schema_newv(schemaName, SECRET_SCHEMA_NONE, names))
    }()

    private func attributes(_ name: String?) -> OpaquePointer {
        let t = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free)!
        g_hash_table_insert(t, g_strdup("service"), g_strdup(service))
        if let name { g_hash_table_insert(t, g_strdup("account"), g_strdup(name)) }
        return t
    }

    private static func message(_ err: UnsafeMutablePointer<GError>?) -> String {
        guard let err else { return "unknown error" }
        defer { g_error_free(err) }
        return String(cString: err.pointee.message)
    }

    /// The session bus's Secret Service, or a clear error (no session bus, nothing serving `org.freedesktop.secrets`).
    private func withService<T>(_ what: String, _ body: (UnsafeMutablePointer<SecretService>) throws -> T) throws -> T {
        var err: UnsafeMutablePointer<GError>?
        guard let svc = secret_service_get_sync(SECRET_SERVICE_OPEN_SESSION, nil, &err) else {
            throw CredentialStoreError.secretService(what, "the Secret Service is not reachable (\(Self.message(err))). "
                + "Pairings are kept only in the Secret Service (gnome-keyring or KWallet) on the session bus; run inside the "
                + "desktop session, or over SSH set DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus.")
        }
        defer { g_object_unref(svc) }
        return try body(svc)
    }

    public func save(_ c: HostCredential) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .millisecondsSince1970
        let json = String(decoding: try enc.encode(c), as: UTF8.self)
        try withService("save") { svc in
            let attrs = attributes(c.name)
            defer { g_hash_table_unref(attrs) }
            let value = secret_value_new(json, -1, "application/json")
            defer { secret_value_unref(UnsafeMutableRawPointer(value)) }
            var err: UnsafeMutablePointer<GError>?
            // Replaces an item with the same attributes.
            guard secret_service_store_sync(svc, UnsafePointer(Self.schema), attrs, "default", "Agent Board link: \(c.name)", value, nil, &err) != 0 else {
                throw CredentialStoreError.secretService("save", Self.message(err))
            }
        }
    }

    public func load(_ name: String) throws -> HostCredential {
        let text: String = try withService("read") { svc in
            let attrs = attributes(name)
            defer { g_hash_table_unref(attrs) }
            var err: UnsafeMutablePointer<GError>?
            guard let value = secret_service_lookup_sync(svc, UnsafePointer(Self.schema), attrs, nil, &err) else {
                if err != nil { throw CredentialStoreError.secretService("read", Self.message(err)) }
                throw CredentialStoreError.notFound(name)
            }
            defer { secret_value_unref(UnsafeMutableRawPointer(value)) }
            guard let t = secret_value_get_text(value) else { throw CredentialStoreError.corrupt(name) }
            return String(cString: t)
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .millisecondsSince1970
        guard let c = try? dec.decode(HostCredential.self, from: Data(text.utf8)) else { throw CredentialStoreError.corrupt(name) }
        return c
    }

    /// Host names, without reading any secret.
    public func names() throws -> [String] {
        try withService("list") { svc in
            let attrs = attributes(nil)
            defer { g_hash_table_unref(attrs) }
            var err: UnsafeMutablePointer<GError>?
            let list = secret_service_search_sync(svc, UnsafePointer(Self.schema), attrs, SECRET_SEARCH_ALL, nil, &err)
            if list == nil, err != nil { throw CredentialStoreError.secretService("list", Self.message(err)) }
            defer { g_list_free_full(list, g_object_unref) }
            var out: [String] = []
            var node = list
            while let n = node {
                if let item = n.pointee.data, let a = secret_item_get_attributes(item.assumingMemoryBound(to: SecretItem.self)) {
                    if let v = g_hash_table_lookup(a, "account") { out.append(String(cString: v.assumingMemoryBound(to: CChar.self))) }
                    g_hash_table_unref(a)
                }
                node = n.pointee.next
            }
            return out.sorted()
        }
    }

    /// Another secret as text in this store's service (the phone board's Web Push key): `account` names it.
    public func saveText(_ text: String, account: String, label: String) throws {
        try withService("save") { svc in
            let attrs = attributes(account)
            defer { g_hash_table_unref(attrs) }
            let value = secret_value_new(text, -1, "text/plain")
            defer { secret_value_unref(UnsafeMutableRawPointer(value)) }
            var err: UnsafeMutablePointer<GError>?
            guard secret_service_store_sync(svc, UnsafePointer(Self.schema), attrs, "default", label, value, nil, &err) != 0 else {
                throw CredentialStoreError.secretService("save", Self.message(err))
            }
        }
    }

    /// The text saved under `account`, or nil when there is none.
    public func loadText(account: String) throws -> String? {
        try withService("read") { svc in
            let attrs = attributes(account)
            defer { g_hash_table_unref(attrs) }
            var err: UnsafeMutablePointer<GError>?
            guard let value = secret_service_lookup_sync(svc, UnsafePointer(Self.schema), attrs, nil, &err) else {
                if err != nil { throw CredentialStoreError.secretService("read", Self.message(err)) }
                return nil
            }
            defer { secret_value_unref(UnsafeMutableRawPointer(value)) }
            return secret_value_get_text(value).map { String(cString: $0) }
        }
    }

    /// The Keychain's partition fix has no Linux counterpart; kept so the board's code is the same on both.
    public func recreate(_ c: HostCredential) throws {
        try delete(c.name)
        try save(c)
    }

    public func delete(_ name: String) throws {
        try withService("delete") { svc in
            let attrs = attributes(name)
            defer { g_hash_table_unref(attrs) }
            var err: UnsafeMutablePointer<GError>?
            // false with no error: nothing matched.
            if secret_service_clear_sync(svc, UnsafePointer(Self.schema), attrs, nil, &err) == 0, err != nil {
                throw CredentialStoreError.secretService("delete", Self.message(err))
            }
        }
    }
}
#endif
