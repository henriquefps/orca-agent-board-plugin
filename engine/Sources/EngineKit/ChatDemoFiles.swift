import Foundation
import OrcaLink

// `--demo`: the files the demo chat's reply cites (an image, a video, a PDF, a text file and one that is gone), so the
// phone's file links work with nothing real behind them. Workspace-relative paths resolve as workspace files, `~/…`
// ones as grants, as on a real host.
enum DemoFiles {
    struct File { var data: Data; var workspace: Bool }

    static let all: [String: File] = [
        "docs/screenshots/profiles-empty.png": File(data: png(width: 480, height: 300), workspace: true),
        "~/Downloads/profiles-walkthrough.webm": File(data: Data(base64Encoded: webm)!, workspace: false),
        "~/Downloads/profiles-report.pdf": File(data: Data(pdf.utf8), workspace: false),
        "notes/profiles-plan.md": File(data: Data(plan.utf8), workspace: true),
        // Attachments of the first message, in Orca's attachment folder: a POSIX host's and a Windows one's.
        attachedImage: File(data: png(width: 480, height: 300), workspace: false),
        attachedPlan: File(data: Data(plan.utf8), workspace: false),
    ]

    static let attachedImage = "/home/me/.config/orca/agent-session-attachments/0b1c2d3e-0000-4000-a000-000000000001/Crash screenshot.png"
    static let attachedPlan = #"C:\Users\me\AppData\Roaming\orca\agent-session-attachments\0b1c2d3e-0000-4000-a000-000000000002\Profile plan 2026-12-14.md"#
    /// Attached too, but gone from the host: its chip stays a plain one.
    static let attachedGone = "/home/me/.config/orca/agent-session-attachments/0b1c2d3e-0000-4000-a000-000000000003/crash.log"
    /// A voice note with a long name: its chip must shrink inside the bubble (gone from the host too).
    static let attachedLong = "/home/me/.config/orca/agent-session-attachments/0b1c2d3e-0000-4000-a000-000000000004/WhatsApp Audio 2026-12-15 at 20.09.03.opus"

    /// Where a demo file lives: `~/…` under the demo home, a workspace file under the demo workspace, an absolute path as is.
    static func absolute(_ path: String, _ f: File) -> String {
        f.workspace ? "/demo/workspace/\(path)" : path.hasPrefix("~/") ? "/demo/home/\(path.dropFirst(2))" : path
    }

    static func resolve(_ path: String) -> PathResolution {
        guard let f = all[path] else { return PathResolution(LinkJSON(["exists": false, "isDirectory": false])) }
        let abs = absolute(path, f)
        let target: [String: Any] = f.workspace
            ? ["kind": "worktree-file", "provider": "local", "relativePath": path, "absolutePath": abs]
            : ["kind": "absolute-file", "provider": "local", "absolutePath": abs, "grantId": "demo-grant", "byteLength": f.data.count]
        return PathResolution(LinkJSON(["worktree": "demo", "relativePath": f.workspace ? path as Any : NSNull(), "absolutePath": abs,
                                        "exists": true, "isDirectory": false, "openTarget": target]))
    }

    static func file(_ s: FileSource) -> Data? {
        switch s {
        case .workspace(_, let rel): return all[rel]?.data
        case .grant(_, _, let abs): return all.first { absolute($0.key, $0.value) == abs }?.value.data
        }
    }

    static let plan = """
    # Empty profile list

    1. Guard the first profile in `ProfileList`.
    2. Show the empty state when there is none.
    3. Tests: empty, one profile, a removed selection.

    ```swift
    guard let first = profiles.first else { return .empty }
    ```
    """

    /// A one-page PDF that says what the fix was.
    static var pdf: String {
        let text = "BT /F1 18 Tf 60 740 Td (Empty profiles: report) Tj 0 -30 Td /F1 12 Tf (The list no longer reads the first profile before checking it.) Tj ET"
        let objs = ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
                    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>", "<< /Length \(text.utf8.count) >>\nstream\n\(text)\nendstream"]
        var out = "%PDF-1.4\n", offsets: [Int] = []
        for (i, o) in objs.enumerated() { offsets.append(out.utf8.count); out += "\(i + 1) 0 obj\n\(o)\nendobj\n" }
        let xref = out.utf8.count
        out += "xref\n0 \(objs.count + 1)\n0000000000 65535 f \n" + offsets.map { String(format: "%010d 00000 n \n", $0) }.joined()
        out += "trailer\n<< /Size \(objs.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return out
    }

    /// A made-up screenshot: a window with a header and an empty state, on a gradient. PNG with stored (uncompressed)
    /// deflate blocks, so it needs no zlib.
    static func png(width w: Int, height h: Int) -> Data {
        var raw = [UInt8](); raw.reserveCapacity((w * 3 + 1) * h)
        for y in 0..<h {
            raw.append(0)
            for x in 0..<w {
                var c = (UInt8(40 + 60 * y / h), UInt8(90 + 70 * x / w), UInt8(200 - 40 * y / h))
                let inWin = x >= 60 && x < w - 60 && y >= 40 && y < h - 40
                if inWin { c = (250, 250, 250) }
                if inWin && y < 72 { c = (37, 99, 235) }
                if inWin && y >= 120 && y < 132 && x >= 140 && x < w - 140 { c = (200, 200, 205) }
                if inWin && y >= 150 && y < 160 && x >= 170 && x < w - 170 { c = (220, 220, 225) }
                if inWin && y >= 190 && y < 218 && x >= w / 2 - 60 && x < w / 2 + 60 { c = (37, 99, 235) }
                raw += [c.0, c.1, c.2]
            }
        }
        var z: [UInt8] = [0x78, 0x01]
        var i = 0
        while i < raw.count {
            let n = min(65535, raw.count - i)
            z.append(i + n == raw.count ? 1 : 0)
            z += [UInt8(n & 0xff), UInt8(n >> 8), UInt8(~n & 0xff), UInt8((~n >> 8) & 0xff)]
            z += raw[i..<i + n]
            i += n
        }
        var a: UInt32 = 1, b: UInt32 = 0
        for v in raw { a = (a + UInt32(v)) % 65521; b = (b + a) % 65521 }
        z += be(b << 16 | a)
        func chunk(_ type: String, _ d: [UInt8]) -> [UInt8] {
            let td = Array(type.utf8) + d
            return be(UInt32(d.count)) + td + be(crc32(td))
        }
        let ihdr = be(UInt32(w)) + be(UInt32(h)) + [8, 2, 0, 0, 0]
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + chunk("IHDR", ihdr) + chunk("IDAT", z) + chunk("IEND", []))
    }

    static func be(_ v: UInt32) -> [UInt8] { [UInt8(v >> 24), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)] }

    static func crc32(_ d: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for v in d {
            c ^= UInt32(v)
            for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        }
        return ~c
    }

    /// A 4-second test pattern (VP9 in WebM, which every Chromium plays).
    static let webm = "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"
}
