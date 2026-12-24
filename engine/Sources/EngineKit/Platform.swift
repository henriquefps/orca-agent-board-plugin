import AgentBoardCore
import Foundation

// What differs by platform, behind one interface (`EnginePlatform`: Linux here, macOS in PlatformMac.swift), then the
// settings file, the log, the strings and the bot picture cache. The keys' store is `CredentialStore` on both (the
// Secret Service or the Keychain); what starts the engine is a script and a unit (linux/install.sh, mac/install-server.sh).

public protocol EnginePlatform {
    /// Names the engine's folders and its keys' services (`dev.hfps.<name>.push`).
    static var name: String { get }
    static func paths(env: [String: String], home: String) -> EnginePaths
    /// The settings the engine shares with this computer's app. `writes`: see `FilePrefsStorage`.
    static func settings(_ paths: EnginePaths, writes: Set<String>?) -> SharedPrefs
    /// Where the keys are, in words, and the command that restarts the service.
    static var keyStore: String { get }
    static var restart: String { get }
    /// The person's languages when the environment names none.
    static var languages: [String] { get }
}

#if os(macOS)
public typealias Platform = MacPlatform
#else
public typealias Platform = LinuxPlatform
#endif

/// The engine's own folders.
public struct EnginePaths: Sendable, Equatable {
    /// Settings, the Tasks and Inbox data, the phones.
    public var config: String
    public var cache: String
    public var logs: String

    public init(config: String, cache: String, logs: String) { self.config = config; self.cache = cache; self.logs = logs }
    public init() { self = Platform.paths(env: ProcessInfo.processInfo.environment, home: NSHomeDirectory()) }

    public var settingsFile: String { "\(config)/settings.json" }
    public var avatarDir: String { "\(cache)/avatars" }
    public var logFile: String { "\(logs)/engine.log" }
    /// `--serve`'s own log: the Linux app's engine rotates engine.log.
    public var serveLog: String { "\(logs)/serve.log" }
}

/// The XDG base folders (each `$XDG_*_HOME`, else its default under the home folder), the settings file, the Secret
/// Service and the systemd user service.
public enum LinuxPlatform: EnginePlatform {
    public static let name = "agent-board"
    public static func paths(env: [String: String], home: String) -> EnginePaths {
        func dir(_ key: String, _ fallback: String) -> String {
            // The spec ignores relative values.
            if let v = env[key], v.hasPrefix("/") { return "\(v)/\(name)" }
            return "\((home as NSString).appendingPathComponent(fallback))/\(name)"
        }
        return EnginePaths(config: dir("XDG_CONFIG_HOME", ".config"), cache: dir("XDG_CACHE_HOME", ".cache"), logs: dir("XDG_STATE_HOME", ".local/state"))
    }
    public static func settings(_ paths: EnginePaths, writes: Set<String>?) -> SharedPrefs { FilePrefsStorage(path: paths.settingsFile, writes: writes) }
    public static let keyStore = "the Secret Service"
    public static let restart = "systemctl --user restart agent-board-serve"
    public static let languages: [String] = []
}

/// Settings another process writes too.
public protocol SharedPrefs: PrefsStorage {
    /// The key as it is saved now, which the other process may have written.
    func saved(_ key: String) -> Data?
    /// Changes when the saved settings do.
    var stamp: AnyHashable? { get }
}

// MARK: Settings file

/// `PrefsStorage` as a JSON file (`$XDG_CONFIG_HOME/agent-board/settings.json`): an object of the settings' keys.
/// Filters and profiles (Core's `data` values) are stored as the JSON they are, so the file reads as plain JSON.
/// Every change rewrites the file atomically (a temporary file renamed over it) with mode 0600. Settings only: the
/// OrcaLink credentials live in Secret Service.
public final class FilePrefsStorage: SharedPrefs, @unchecked Sendable {
    public let path: String
    private let lock = NSLock()
    private var values: [String: WireValue]
    /// The keys written to the file, nil for all; a change to another key stays in memory (`--serve` writes the
    /// profiles only: each phone's view is its own, and the other settings are the Linux app's).
    let writes: Set<String>?

    public init(path: String, writes: Set<String>? = nil) {
        self.path = path
        self.writes = writes
        values = Self.read(path) ?? [:]
    }

    private static func read(_ path: String) -> [String: WireValue]? {
        FileManager.default.contents(atPath: path).flatMap { WireValue.parse($0)?.object }
    }

    /// The key as the file has it now, which another engine may have written.
    public func saved(_ key: String) -> Data? { Self.read(path)?[key]?.encoded() }

    public var stamp: AnyHashable? { (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date }

    private func get(_ key: String) -> WireValue? { lock.withLock { values[key] } }

    public func bool(_ key: String) -> Bool? { get(key)?.bool }
    public func int(_ key: String) -> Int? { get(key)?.int }
    public func double(_ key: String) -> Double? { get(key)?.double }
    public func string(_ key: String) -> String? { get(key)?.string }
    public func strings(_ key: String) -> [String]? { get(key)?.strings }
    public func map(_ key: String) -> [String: String]? {
        guard let o = get(key)?.object else { return nil }
        var out: [String: String] = [:]
        for (k, v) in o { guard let s = v.string else { return nil }; out[k] = s }
        return out
    }
    public func data(_ key: String) -> Data? {
        guard let v = get(key) else { return nil }
        if case .string(let s) = v, s.hasPrefix("base64:") { return Data(base64Encoded: String(s.dropFirst(7))) }
        return v.encoded()
    }

    public func set(_ key: String, _ value: PrefValue?) {
        let written = writes?.contains(key) ?? true
        lock.withLock {
            // Over what the file has now, so a key the other engine wrote stays.
            // shortcut: no lock between the read and the rename; add flock if two engines ever write at the same moment.
            if written, let now = Self.read(path) { values = now }
            if let value { values[key] = Self.wire(value) } else { values[key] = nil }
        }
        if written { save() }
    }

    static func wire(_ v: PrefValue) -> WireValue {
        switch v {
        case .bool(let b): return .bool(b)
        case .int(let i): return .int(Int64(i))
        case .double(let d): return .double(d)
        case .string(let s): return .string(s)
        case .strings(let a): return .array(a.map(WireValue.string))
        case .map(let m): return .object(m.mapValues(WireValue.string))
        case .data(let d): return WireValue.parse(d) ?? .string("base64:" + d.base64EncodedString())
        }
    }

    /// The whole file, written to a temporary file in the same folder and renamed over the old one.
    public func save() {
        let snapshot = lock.withLock { values }
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? e.encode(WireValue.object(snapshot)) else { return }
        let dir = (path as NSString).deletingLastPathComponent
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let tmp = "\(dir)/.settings.\(getpid()).\(UInt32.random(in: 0...UInt32.max)).tmp"
        guard fm.createFile(atPath: tmp, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        chmod(tmp, 0o600)
        if rename(tmp, path) != 0 { unlink(tmp) }
    }
}

// MARK: Log

/// stderr and a file in `EnginePaths.logs`. Callers never pass tokens, access links or pairing codes.
public final class EngineLog: @unchecked Sendable {
    public static let shared = EngineLog()
    private let lock = NSLock()
    private var file: FileHandle?
    public var toStderr = true

    public func open(_ path: String) {
        let dir = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Start a new log past 2 MB, keeping one old one.
        if let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber, size.intValue > 2_000_000 {
            try? FileManager.default.removeItem(atPath: path + ".1")
            try? FileManager.default.moveItem(atPath: path, toPath: path + ".1")
        }
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        lock.withLock {
            file = FileHandle(forWritingAtPath: path)
            file?.seekToEndOfFile()
        }
    }

    public func note(_ text: String) {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let line = "\(f.string(from: Date())) \(text)\n"
        lock.withLock {
            if toStderr { FileHandle.standardError.write(Data(line.utf8)) }
            file?.write(Data(line.utf8))
        }
    }
}

public func log(_ text: String) { EngineLog.shared.note(text) }

// MARK: Strings

/// The Mac app's `Localizable.strings` (`"key" = "value";`, generated by `mac/scripts/gen-strings.py`).
public enum StringsFile {
    public static func parse(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        var i = text.startIndex
        func skipSpace() {
            while i < text.endIndex {
                if text[i].isWhitespace { i = text.index(after: i); continue }
                if text[i...].hasPrefix("/*") {
                    if let r = text[i...].range(of: "*/") { i = r.upperBound } else { i = text.endIndex }
                    continue
                }
                if text[i...].hasPrefix("//") {
                    while i < text.endIndex, text[i] != "\n" { i = text.index(after: i) }
                    continue
                }
                break
            }
        }
        func quoted() -> String? {
            guard i < text.endIndex, text[i] == "\"" else { return nil }
            i = text.index(after: i)
            var s = ""
            while i < text.endIndex, text[i] != "\"" {
                if text[i] == "\\" {
                    i = text.index(after: i)
                    guard i < text.endIndex else { break }
                    switch text[i] {
                    case "n": s.append("\n")
                    case "t": s.append("\t")
                    case "r": s.append("\r")
                    default: s.append(text[i])
                    }
                } else {
                    s.append(text[i])
                }
                i = text.index(after: i)
            }
            if i < text.endIndex { i = text.index(after: i) }
            return s
        }
        while true {
            skipSpace()
            guard let k = quoted() else { break }
            skipSpace()
            guard i < text.endIndex, text[i] == "=" else { break }
            i = text.index(after: i)
            skipSpace()
            guard let v = quoted() else { break }
            skipSpace()
            if i < text.endIndex, text[i] == ";" { i = text.index(after: i) }
            out[k] = v
        }
        return out
    }

    /// pt-BR when the locale says Portuguese (`LC_ALL`, then `LC_MESSAGES`, then `LANG`, the first one set), or
    /// the system's first language does when none is set (launchd sets none); else English.
    public static func language(env: [String: String] = ProcessInfo.processInfo.environment, system: [String] = Platform.languages) -> String {
        for k in ["LC_ALL", "LC_MESSAGES", "LANG"] {
            if let v = env[k], !v.isEmpty { return v.lowercased().hasPrefix("pt") ? "pt-BR" : "en" }
        }
        return system.first?.lowercased().hasPrefix("pt") == true ? "pt-BR" : "en"
    }

    /// The folder holding `en.lproj` and `pt-BR.lproj`: `$AGENT_BOARD_STRINGS`, `<prefix>/share/agent-board/strings`
    /// beside the executable, or the repo's `mac/resources` above it (a development build).
    public static func directory(env: [String: String] = ProcessInfo.processInfo.environment,
                                 executable: String = CommandLine.arguments.first ?? "") -> String? {
        let fm = FileManager.default
        func has(_ d: String) -> Bool { fm.fileExists(atPath: "\(d)/en.lproj/Localizable.strings") }
        if let d = env["AGENT_BOARD_STRINGS"], has(d) { return d }
        let exe = URL(fileURLWithPath: executable).resolvingSymlinksInPath().deletingLastPathComponent()
        // `<prefix>/bin/x` or `<prefix>/libexec/agent-board/x`.
        for prefix in [exe.deletingLastPathComponent(), exe.deletingLastPathComponent().deletingLastPathComponent()] {
            let share = prefix.appendingPathComponent("share/agent-board/strings").path
            if has(share) { return share }
        }
        var dir = exe
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("mac/resources").path
            if has(candidate) { return candidate }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    /// The translation table for `language` (empty for English: the keys are English).
    public static func table(language: String, directory: String?) -> [String: String] {
        guard language != "en", let directory,
              let text = try? String(contentsOfFile: "\(directory)/\(language).lproj/Localizable.strings", encoding: .utf8) else { return [:] }
        return parse(text)
    }

    /// Points Core's `L` at the table.
    public static func install(_ table: [String: String]) {
        Localization.lookup = { key in table[key] ?? key }
    }
}

// MARK: Bot pictures

/// Uploaded bot pictures (`bots.avatar.read`) as PNG files under `$XDG_CACHE_HOME/agent-board/avatars/`, named by
/// a hash of the picture's key (`<host>|<bot id>|<version>`), so a new upload gets a new file. The interface gets
/// the path.
public struct AvatarCache: Sendable {
    public let dir: String
    public init(dir: String) { self.dir = dir }

    /// FNV-1a 64 of the key, as 16 hex digits.
    public static func fileName(_ key: String) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in key.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return String(format: "%016llx.png", h)
    }

    public func path(_ key: String) -> String { "\(dir)/\(Self.fileName(key))" }

    /// The picture's file, written once.
    public func file(key: String, png: Data) -> String? {
        let p = path(key)
        let fm = FileManager.default
        if fm.fileExists(atPath: p) { return p }
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let tmp = p + ".tmp"
        guard fm.createFile(atPath: tmp, contents: png, attributes: [.posixPermissions: 0o600]) else { return nil }
        if rename(tmp, p) != 0 { unlink(tmp); return nil }
        return p
    }
}
