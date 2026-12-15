import Foundation

// A file an agent names in a chat ("the screenshot is at ~/Downloads/review.png"), read the way Orca mobile reads it:
// `files.resolveTerminalPath` with the chat as context turns the path into a resolution (a workspace file, or for a
// file outside the workspace a grant for this client), then the workspace's file reads or the grant's reads page it.
// Orca decides what may be read (it refuses `~/` on SSH workspaces, for one); these calls never widen that.

public enum FileMethod {
    public static let resolveTerminalPath = "files.resolveTerminalPath"
    public static let stat = "files.stat"
    public static let readChunk = "files.readChunk"
    public static let statTerminalArtifact = "files.statTerminalArtifact"
    public static let readTerminalArtifactPreview = "files.readTerminalArtifactPreview"
    public static let readTerminalArtifactChunk = "files.readTerminalArtifactChunk"
    /// The most a chunk read may ask for (Orca's `FileChunkRange`).
    public static let maxChunk = 512 * 1024
}

/// How a resolved file is read: a workspace's file (`files.stat`/`files.readChunk`) or a grant (`files.*TerminalArtifact*`).
public enum FileSource: Codable, Equatable, Sendable {
    /// `worktree` is a selector (`id:<worktree id>`).
    case workspace(worktree: String, relativePath: String)
    case grant(worktree: String, grantId: String, absolutePath: String)
}

/// What `files.resolveTerminalPath` answers (`RuntimeTerminalPathResolution`), read tolerantly.
public struct PathResolution: Codable, Equatable, Sendable {
    public var worktree: String?
    public var relativePath: String?
    public var absolutePath: String?
    public var exists: Bool
    public var isDirectory: Bool
    public var target: OpenTarget?

    public struct OpenTarget: Codable, Equatable, Sendable {
        /// `worktree-file` or `absolute-file`.
        public var kind: String
        /// `local`, `ssh`, … (a workspace file's route; `files.readChunk` reads local ones only).
        public var provider: String?
        public var relativePath: String?
        public var absolutePath: String?
        public var grantId: String?
        public var byteLength: Int64?
        /// The host found binary content (a grant serves it as bytes only).
        public var binary: Bool
    }

    public init(_ j: LinkJSON) {
        worktree = j["worktree"].optString
        relativePath = j["relativePath"].optString
        absolutePath = j["absolutePath"].optString
        exists = j["exists"].isTrue
        isDirectory = j["isDirectory"].isTrue
        let t = j["openTarget"]
        if let kind = t["kind"].optString {
            target = OpenTarget(kind: kind, provider: t["provider"].optString, relativePath: t["relativePath"].optString,
                                absolutePath: t["absolutePath"].optString, grantId: t["grantId"].optString,
                                byteLength: t["byteLength"].isNull ? nil : t["byteLength"].int, binary: t["binary"].isTrue)
        }
    }

    /// Where to read it, or nil when it can't be read from here: missing, a folder, a workspace file on another route
    /// than this host's disk (SSH), or a target this client doesn't know. `fallback` is the selector the request used.
    public func source(fallback selector: String) -> FileSource? {
        guard exists, !isDirectory, let t = target else { return nil }
        let wt = worktree.map { "id:\($0)" } ?? selector
        switch t.kind {
        case "worktree-file":
            guard (t.provider ?? "local") == "local", let rel = t.relativePath ?? relativePath, !rel.isEmpty else { return nil }
            return .workspace(worktree: wt, relativePath: rel)
        case "absolute-file":
            guard let g = t.grantId, let p = t.absolutePath ?? absolutePath else { return nil }
            return .grant(worktree: wt, grantId: g, absolutePath: p)
        default:
            return nil
        }
    }
}

public struct FileStat: Codable, Equatable, Sendable {
    public var size: Int64
    public var isDirectory: Bool
    /// ms since 1970.
    public var mtime: Double?
    public init(size: Int64, isDirectory: Bool = false, mtime: Double? = nil) { self.size = size; self.isDirectory = isDirectory; self.mtime = mtime }
    public init(_ j: LinkJSON) {
        size = j["size"].int; isDirectory = j["isDirectory"].isTrue
        mtime = (j["mtime"].raw as? NSNumber)?.doubleValue
    }
}

/// One page of a file (`{contentBase64, bytesRead, eof}`).
public struct FileChunk: Codable, Equatable, Sendable {
    public var data: Data
    public var eof: Bool
    public init(data: Data, eof: Bool) { self.data = data; self.eof = eof }
    public init(_ j: LinkJSON) throws {
        guard let d = Data(base64Encoded: j["contentBase64"].string) else { throw RPCError(code: "invalid_runtime_response", message: "A chunk without content.") }
        data = d; eof = j["eof"].isTrue
    }
}

/// `files.readTerminalArtifactPreview`: an image's bytes (base64) or a text file's text.
public struct FilePreview: Codable, Equatable, Sendable {
    public var content: String
    public var isBinary: Bool
    public var isImage: Bool
    public var mimeType: String?
    public init(_ j: LinkJSON) {
        content = j["content"].string; isBinary = j["isBinary"].isTrue; isImage = j["isImage"].isTrue; mimeType = j["mimeType"].optString
    }
}

/// The requests' params, as Orca mobile sends them (`mobile-file-tap-open.ts`, the goldens in `mobile/rpc-foundation`).
public enum FileParams {
    /// A path a native chat cites: resolved from the chat's own folder (the task folder, else the workspace), across
    /// workspaces of the same host, and against the chat's session for media it saved.
    public static func resolve(worktree: String, sessionId: String, pathText: String) -> [String: Any] {
        ["worktree": worktree, "pathText": pathText, "crossWorkspace": true,
         "nativeChatContext": ["tabId": "structured-agent-session-\(sessionId)", "sessionId": sessionId]]
    }

    public static func stat(_ s: FileSource) -> (method: String, params: [String: Any]) {
        switch s {
        case .workspace(let w, let rel): return (FileMethod.stat, ["worktree": w, "relativePath": rel])
        case .grant(let w, let g, let p): return (FileMethod.statTerminalArtifact, ["worktree": w, "grantId": g, "absolutePath": p])
        }
    }

    public static func chunk(_ s: FileSource, offset: Int64, length: Int) -> (method: String, params: [String: Any]) {
        let len = max(1, min(length, FileMethod.maxChunk))
        switch s {
        case .workspace(let w, let rel):
            return (FileMethod.readChunk, ["worktree": w, "relativePath": rel, "offset": offset, "length": len])
        case .grant(let w, let g, let p):
            return (FileMethod.readTerminalArtifactChunk, ["worktree": w, "grantId": g, "absolutePath": p, "offset": offset, "length": len])
        }
    }

    /// Error codes that mean the grant is gone or the file changed under it: resolve the path again for a new one.
    public static func grantLost(_ e: Error) -> Bool {
        guard let r = e as? RPCError else { return false }
        let s = "\(r.code) \(r.message)"
        return s.contains("terminal_file_grant")
    }
}

extension OrcaLinkConnection {
    /// A path a chat cites, resolved on its host (absolute, `~/…`, or relative to the chat's folder).
    public func resolveChatPath(worktree: String, sessionId: String, pathText: String) async throws -> PathResolution {
        PathResolution(try await call(FileMethod.resolveTerminalPath, params: FileParams.resolve(worktree: worktree, sessionId: sessionId, pathText: pathText), timeout: 10))
    }

    public func fileStat(_ source: FileSource) async throws -> FileStat {
        let (m, p) = FileParams.stat(source)
        return FileStat(try await call(m, params: p, timeout: 15))
    }

    /// At most 512 KiB from `offset`.
    public func fileChunk(_ source: FileSource, offset: Int64, length: Int) async throws -> FileChunk {
        let (m, p) = FileParams.chunk(source, offset: offset, length: length)
        return try FileChunk(try await call(m, params: p, timeout: 30))
    }

    /// A granted file's preview: an image whole (base64), or text.
    public func fileArtifactPreview(worktree: String, grantId: String, absolutePath: String) async throws -> FilePreview {
        FilePreview(try await call(FileMethod.readTerminalArtifactPreview, params: ["worktree": worktree, "grantId": grantId, "absolutePath": absolutePath], timeout: 30))
    }
}
