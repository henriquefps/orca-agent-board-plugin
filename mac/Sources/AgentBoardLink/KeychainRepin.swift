import Foundation
import OrcaLink
#if canImport(Security)
import Security
#endif

/// Moves the board's Keychain items to the app's signing team, once per item and team (see
/// `CredentialStore.recreate`). Earlier builds had no Team ID, so their items are pinned to one build's code hash;
/// after one "Always Allow" on the first read, the item is re-created by this team-signed build and later builds of
/// the same team read it without a prompt. Without a Team ID (local or ad-hoc signing) it does nothing, nor outside the
/// app: the phone's engine reads the same items and leaves them the app's.
public enum KeychainRepin {
    /// The running app's Team ID, if its signature has one. Always nil on Linux (no code-signing teams, nothing to move).
    #if !canImport(Security)
    public static let teamId: String? = nil
    #else
    public static let teamId: String? = {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var st: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &st) == errSecSuccess, let st else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(st, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }()
    #endif

    private static let key = "keychainRepinnedTeam"
    private static let lock = NSLock()

    /// Whether this item still has to move to `team` (`done` holds account → team of the items already moved).
    public static func needed(_ account: String, team: String?, done: [String: String]) -> Bool {
        guard let team, !team.isEmpty else { return false }
        return done[account] != team
    }

    /// After a successful read: re-creates the item once for this app's team. Returns true when it did.
    @discardableResult
    public static func afterRead(_ c: HostCredential, store: CredentialStore, defaults: UserDefaults = .standard) -> Bool {
        guard Bundle.main.bundleIdentifier == "dev.hfps.agent-board" else { return false }
        return lock.withLock {
            let done = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
            guard needed(c.name, team: teamId, done: done), let team = teamId else { return false }
            do { try store.recreate(c) } catch { return false }
            var d = done
            d[c.name] = team
            defaults.set(d, forKey: key)
            return true
        }
    }
}
