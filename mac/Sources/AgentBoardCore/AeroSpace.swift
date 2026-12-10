import Foundation

/// Talks to AeroSpace (the tiling window manager) through its CLI, when it is installed.
/// Everything degrades silently: no binary or a failing command simply means "not managed".
public enum AeroSpace {
    public struct Window: Equatable, Sendable {
        public var id: Int
        public var bundleID: String
        public var layout: String
        public var isFloating: Bool { layout == "floating" }
    }

    public static let candidates = ["/opt/homebrew/bin/aerospace", "/usr/local/bin/aerospace"]

    public static func resolve(override: String) -> String? {
        let fm = FileManager.default
        let o = override.trimmingCharacters(in: .whitespaces)
        if !o.isEmpty { return fm.isExecutableFile(atPath: o) ? o : nil }
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    public static let listFormat = "%{window-id}|%{app-bundle-id}|%{window-layout}"

    public static func parseWindows(_ output: String) -> [Window] {
        output.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count >= 3, let id = Int(f[0]) else { return nil }
            return Window(id: id, bundleID: f[1], layout: f[2])
        }
    }

    /// The width the user's own drag may reach: never below `lo`, never above `hi`.
    public static func clampWidth(_ w: Double, min lo: Double, max hi: Double) -> Double { Swift.min(Swift.max(w, lo), hi) }

    /// Width to ask AeroSpace for: the current one clamped to the preferred range.
    public static func targetWidth(current: Double, min lo: Double, max hi: Double) -> Int { Int(clampWidth(current, min: lo, max: hi).rounded()) }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out; p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public static func windows(path: String) -> [Window] {
        run(path, ["list-windows", "--all", "--format", listFormat]).map(parseWindows) ?? []
    }

    /// Sets the width of this app's tiled windows through AeroSpace. Returns how many windows it resized.
    @discardableResult
    public static func setWidth(_ width: Int, bundleID: String, path: String) -> Int {
        var n = 0
        for w in windows(path: path) where w.bundleID == bundleID && !w.isFloating {
            if run(path, ["resize", "--window-id", String(w.id), "width", String(width)]) != nil { n += 1 }
        }
        return n
    }
}
