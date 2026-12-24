#if os(macOS)
import AgentBoardCore
import Foundation

/// `~/Library`'s folders, the Mac app's own settings (its defaults domain), the Keychain and a launchd user agent
/// (mac/install-server.sh).
public enum MacPlatform: EnginePlatform {
    /// `$AGENT_BOARD_NAME` gives an install to try folders, settings and Keychain items of its own.
    public static let name: String = {
        let n = ProcessInfo.processInfo.environment["AGENT_BOARD_NAME"] ?? ""
        return n.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil ? n : "agent-board"
    }()
    public static func paths(env: [String: String], home: String) -> EnginePaths {
        EnginePaths(config: "\(home)/Library/Application Support/\(name)", cache: "\(home)/Library/Caches/\(name)", logs: "\(home)/Library/Logs/\(name)")
    }
    public static func settings(_ paths: EnginePaths, writes: Set<String>?) -> SharedPrefs { MacAppPrefs(domain: "dev.hfps.\(name)") }
    public static let keyStore = "the Keychain"
    public static var restart: String { "launchctl kickstart -k gui/\(getuid())/dev.hfps.\(name).serve" }
    public static var languages: [String] { Locale.preferredLanguages }
}

/// The Mac app's settings, read as they are; of them only the profiles are ever written.
public final class MacAppPrefs: UserDefaultsPrefs, SharedPrefs {
    private let domain: String
    public init(domain: String) { self.domain = domain; super.init(UserDefaults(suiteName: domain)!) }
    public override func set(_ key: String, _ value: PrefValue?) { if key == PrefKey.profiles { super.set(key, value) } }
    public func saved(_ key: String) -> Data? { data(key) }
    public var stamp: AnyHashable? { UserDefaults.standard.persistentDomain(forName: domain) as NSDictionary? }
}
#endif
