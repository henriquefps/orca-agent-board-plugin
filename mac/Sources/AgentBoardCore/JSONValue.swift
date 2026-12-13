import Foundation

/// True for a JSON `true`/`false` (as opposed to the numbers 1 and 0). Foundation on Linux has no CFGetTypeID;
/// there booleans are the private `__NSCFBoolean` class.
private func isJSONBoolean(_ n: NSNumber) -> Bool {
#if canImport(Darwin)
    return CFGetTypeID(n) == CFBooleanGetTypeID()
#else
    return String(describing: type(of: n)).contains("Boolean")
#endif
}

/// A tolerant view over Orca's JSON (the CLI's answers change between versions): every accessor
/// returns a neutral value instead of throwing, like the plugin's `obj`/`arr`/`str` helpers.
public struct JSON: @unchecked Sendable {
    public let raw: Any?
    public init(_ raw: Any?) { self.raw = raw }

    public static func parse(_ data: Data) -> JSON? {
        guard let v = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        return JSON(v)
    }

    public subscript(_ key: String) -> JSON { JSON((raw as? [String: Any])?[key]) }
    public var array: [JSON] { ((raw as? [Any]) ?? []).map { JSON($0) } }
    public var isNull: Bool { raw == nil || raw is NSNull }
    public var string: String { (raw as? String) ?? "" }
    public var optString: String? { let s = string; return s.isEmpty ? nil : s }
    public var bool: Bool { (raw as? Bool) ?? false }
    public var isTrue: Bool { (raw as? NSNumber).map { isJSONBoolean($0) && $0.boolValue } ?? false }
    public var number: Double {
        guard let n = raw as? NSNumber, !isJSONBoolean(n) else { return 0 }
        let d = n.doubleValue
        return d.isFinite ? d : 0
    }
    public var int: Int64 { Int64(number) }
    public var object: [String: Any] { (raw as? [String: Any]) ?? [:] }
}

/// `s` clipped to `n` characters with an ellipsis; nil when empty or not a string.
func clip(_ s: String, _ n: Int) -> String? {
    if s.isEmpty { return nil }
    return s.count > n ? String(s.prefix(n - 1)) + "…" : s
}
