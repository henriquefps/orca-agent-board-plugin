import Foundation

/// A JSON value with types kept exact (a `true` is never the number 1): the intents the interface sends, and the
/// settings file.
public enum WireValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([WireValue])
    case object([String: WireValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let i = try? c.decode(Int64.self) { self = .int(i); return }
        if let d = try? c.decode(Double.self) { self = .double(d); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([WireValue].self) { self = .array(a); return }
        self = .object(try c.decode([String: WireValue].self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .int(let i): try c.encode(i)
        case .double(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    public static func parse(_ data: Data) -> WireValue? { try? JSONDecoder().decode(WireValue.self, from: data) }

    public func encoded(pretty: Bool = false) -> Data {
        let e = Wire.encoder
        if pretty { e.outputFormatting.insert(.prettyPrinted) }
        return (try? e.encode(self)) ?? Data("null".utf8)
    }

    public subscript(_ key: String) -> WireValue? { if case .object(let o) = self { o[key] } else { nil } }
    public var string: String? { if case .string(let s) = self { s } else { nil } }
    public var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
    public var int: Int? {
        switch self { case .int(let i): Int(i); case .double(let d) where d.rounded() == d: Int(d); default: nil }
    }
    public var double: Double? { switch self { case .int(let i): Double(i); case .double(let d): d; default: nil } }
    public var array: [WireValue]? { if case .array(let a) = self { a } else { nil } }
    public var object: [String: WireValue]? { if case .object(let o) = self { o } else { nil } }
    public var strings: [String]? { array.flatMap { a in let s = a.compactMap(\.string); return s.count == a.count ? s : nil } }
}

public enum Wire {
    /// Sorted keys, so a line is stable (golden files, diffs between states).
    public static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }

    public static func line<T: Encodable>(_ v: T) -> String {
        (try? encoder.encode(v)).map { String(decoding: $0, as: UTF8.self) } ?? #"{"type":"error"}"#
    }
}

/// Writes protocol lines to stdout, one at a time from any thread.
public final class LineWriter: @unchecked Sendable {
    private let lock = NSLock()
    private let handle: FileHandle
    public private(set) var bytes = 0
    public init(_ handle: FileHandle = .standardOutput) { self.handle = handle }
    public func write(_ line: String) {
        lock.withLock {
            let d = Data((line + "\n").utf8)
            bytes += d.count
            handle.write(d)
        }
    }
}
