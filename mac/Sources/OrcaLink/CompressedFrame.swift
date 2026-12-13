#if canImport(Compression)
import Compression
#else
import CZlib
#endif
import Foundation

/// A frame the host gzipped before sealing it as binary (client capability `transport.compressed-frames.v1`):
/// kind byte 0x7a, the inflated payload kind (1 text, 2 binary), the inflated length (u32 little-endian),
/// then one gzip member.
enum CompressedFrame {
    static let kind: UInt8 = 0x7a
    static let headerLength = 6
    /// The host never sends more than this in one reply (REMOTE_RUNTIME_MAX_OUTBOUND_JSON_BYTES / binary frame cap).
    static let maxTextBytes = 4 * 1024 * 1024
    static let maxBinaryBytes = 8 * 1024 * 1024

    enum Payload: Equatable { case text(String), binary([UInt8]) }

    enum Failure: Error { case corrupt(String) }

    /// nil for any other binary frame (it passes through unchanged); throws on a corrupt compressed one.
    static func inflate(_ frame: [UInt8]) throws -> Payload? {
        guard frame.count >= headerLength, frame[0] == kind else { return nil }
        let isText: Bool
        switch frame[1] {
        case 1: isText = true
        case 2: isText = false
        default: return nil
        }
        let claimed = Int(frame[2]) | Int(frame[3]) << 8 | Int(frame[4]) << 16 | Int(frame[5]) << 24
        guard claimed <= (isText ? maxTextBytes : maxBinaryBytes) else { throw Failure.corrupt("claims \(claimed) bytes") }
        let bytes = try Gzip.decompress(Array(frame[headerLength...]), expectedLength: claimed)
        if isText {
            guard let s = String(bytes: bytes, encoding: .utf8) else { throw Failure.corrupt("not UTF-8") }
            return .text(s)
        }
        return .binary(bytes)
    }

    /// The inverse, for tests.
    static func encode(_ payload: Payload, gzipped: [UInt8], inflatedLength: Int) -> [UInt8] {
        let n = UInt32(inflatedLength)
        let k: UInt8 = { if case .text = payload { return 1 } else { return 2 } }()
        return [kind, k, UInt8(n & 0xff), UInt8(n >> 8 & 0xff), UInt8(n >> 16 & 0xff), UInt8(n >> 24 & 0xff)] + gzipped
    }
}

/// One gzip member (RFC 1952) inflated with the Compression framework's raw DEFLATE, checked against its
/// CRC-32 and length trailer.
enum Gzip {
    static func decompress(_ data: [UInt8], expectedLength: Int) throws -> [UInt8] {
        typealias F = CompressedFrame.Failure
        guard data.count >= 18, data[0] == 0x1f, data[1] == 0x8b, data[2] == 8 else { throw F.corrupt("not gzip") }
        let flags = data[3]
        var i = 10
        if flags & 0x04 != 0 { // FEXTRA
            guard i + 2 <= data.count else { throw F.corrupt("truncated extra") }
            i += 2 + (Int(data[i]) | Int(data[i + 1]) << 8)
        }
        if flags & 0x08 != 0 { while i < data.count, data[i] != 0 { i += 1 }; i += 1 } // FNAME
        if flags & 0x10 != 0 { while i < data.count, data[i] != 0 { i += 1 }; i += 1 } // FCOMMENT
        if flags & 0x02 != 0 { i += 2 } // FHCRC
        guard i <= data.count - 8 else { throw F.corrupt("truncated header") }
        let body = Array(data[i..<(data.count - 8)])
        let t = data.count - 8
        let crc = UInt32(data[t]) | UInt32(data[t + 1]) << 8 | UInt32(data[t + 2]) << 16 | UInt32(data[t + 3]) << 24
        let isize = Int(data[t + 4]) | Int(data[t + 5]) << 8 | Int(data[t + 6]) << 16 | Int(data[t + 7]) << 24
        guard isize == expectedLength else { throw F.corrupt("length trailer \(isize) ≠ \(expectedLength)") }
        if expectedLength == 0 { return [] }
        // One byte of room past the claim, so a member that inflates larger is caught rather than cut.
        var out = [UInt8](repeating: 0, count: expectedLength + 1)
        let n = rawInflate(body, into: &out)
        guard n == expectedLength else { throw F.corrupt("inflated to \(n) bytes, expected \(expectedLength)") }
        out.removeLast()
        guard CRC32.checksum(out) == crc else { throw F.corrupt("CRC mismatch") }
        return out
    }
}

#if canImport(Compression)
/// Raw DEFLATE into `out`; the number of bytes written.
private func rawInflate(_ body: [UInt8], into out: inout [UInt8]) -> Int {
    body.withUnsafeBufferPointer { src in
        out.withUnsafeMutableBufferPointer { dst in
            compression_decode_buffer(dst.baseAddress!, dst.count, src.baseAddress!, src.count, nil, COMPRESSION_ZLIB)
        }
    }
}
#else
/// Raw DEFLATE into `out` with zlib (window bits -15: no zlib or gzip wrapper); the number of bytes written, or -1.
private func rawInflate(_ body: [UInt8], into out: inout [UInt8]) -> Int {
    var input = body
    var stream = z_stream()
    guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return -1 }
    defer { inflateEnd(&stream) }
    let outCount = out.count
    return input.withUnsafeMutableBufferPointer { src in
        out.withUnsafeMutableBufferPointer { dst in
            stream.next_in = src.baseAddress
            stream.avail_in = uInt(src.count)
            stream.next_out = dst.baseAddress
            stream.avail_out = uInt(outCount)
            let rc = inflate(&stream, Z_FINISH)
            guard rc == Z_STREAM_END || rc == Z_BUF_ERROR || rc == Z_OK else { return -1 }
            return outCount - Int(stream.avail_out)
        }
    }
}
#endif

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes { c = table[Int((c ^ UInt32(b)) & 0xff)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}
