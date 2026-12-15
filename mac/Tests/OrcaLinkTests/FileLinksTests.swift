import Foundation
import Testing
@testable import OrcaLink

// A chat's cited files, read as Orca mobile reads them. The replies are Orca mobile's own recordings
// (`mobile/rpc-foundation/goldens/file-tap-opens-worktree-file.json`, `files-preview-grant-refresh.json`) and the shapes
// of `terminal-artifacts.ts`.
@Suite struct FileLinksTests {
    static func json(_ s: String) -> LinkJSON { LinkJSON(try! JSONSerialization.jsonObject(with: Data(s.utf8))) }

    @Test func resolveSendsWhatOrcaMobileSendsForAChat() {
        let p = FileParams.resolve(worktree: "id:workspace-1", sessionId: "c68c0ba4", pathText: "~/Downloads/a.png")
        #expect(ChatFingerprint.canonical(p) == ChatFingerprint.canonical([
            "worktree": "id:workspace-1", "pathText": "~/Downloads/a.png", "crossWorkspace": true,
            "nativeChatContext": ["tabId": "structured-agent-session-c68c0ba4", "sessionId": "c68c0ba4"],
        ] as [String: Any]))
    }

    @Test func aWorkspaceFileIsReadWithTheWorkspacesReads() throws {
        let r = PathResolution(Self.json(#"{"exists":true,"isDirectory":false,"worktree":"workspace-2","openTarget":{"absolutePath":"/repo/src/app.ts","kind":"worktree-file","provider":"local","relativePath":"src/app.ts"},"relativePath":"src/app.ts"}"#))
        #expect(r.exists && !r.isDirectory && r.target?.kind == "worktree-file")
        // The file's own workspace (crossWorkspace), not the chat's.
        let s = try #require(r.source(fallback: "id:workspace-1"))
        #expect(s == .workspace(worktree: "id:workspace-2", relativePath: "src/app.ts"))
        #expect(FileParams.stat(s).method == "files.stat")
        let c = FileParams.chunk(s, offset: 10, length: 4 << 20)
        #expect(c.method == "files.readChunk" && ChatFingerprint.canonical(c.params) == #"{"length":524288,"offset":10,"relativePath":"src/app.ts","worktree":"id:workspace-2"}"#)
    }

    @Test func aFileOutsideIsReadThroughItsGrant() throws {
        let r = PathResolution(Self.json(#"{"exists":true,"isDirectory":false,"openTarget":{"absolutePath":"/logs/run.txt","grantId":"grant-2","kind":"absolute-file","provider":"local","byteLength":5}}"#))
        let s = try #require(r.source(fallback: "id:workspace-1"))
        #expect(s == .grant(worktree: "id:workspace-1", grantId: "grant-2", absolutePath: "/logs/run.txt"))
        #expect(r.target?.byteLength == 5 && r.target?.binary == false)
        #expect(ChatFingerprint.canonical(FileParams.stat(s).params) == #"{"absolutePath":"/logs/run.txt","grantId":"grant-2","worktree":"id:workspace-1"}"#)
        #expect(FileParams.stat(s).method == "files.statTerminalArtifact" && FileParams.chunk(s, offset: 0, length: 8).method == "files.readTerminalArtifactChunk")
    }

    @Test func whatCantBeReadHasNoSource() {
        // Missing, a folder, a workspace file on SSH (files.readChunk reads this host's disk only), an unknown target.
        #expect(PathResolution(Self.json(#"{"exists":false,"isDirectory":false}"#)).source(fallback: "id:w") == nil)
        #expect(PathResolution(Self.json(#"{"exists":true,"isDirectory":true,"relativePath":""}"#)).source(fallback: "id:w") == nil)
        #expect(PathResolution(Self.json(#"{"exists":true,"isDirectory":false,"openTarget":{"kind":"worktree-file","provider":"ssh","relativePath":"a.ts"}}"#)).source(fallback: "id:w") == nil)
        #expect(PathResolution(Self.json(#"{"exists":true,"isDirectory":false,"openTarget":{"kind":"something-new"}}"#)).source(fallback: "id:w") == nil)
        #expect(PathResolution(Self.json(#"{"exists":true,"isDirectory":false,"openTarget":{"kind":"absolute-file","absolutePath":"/a"}}"#)).source(fallback: "id:w") == nil)
    }

    @Test func chunksAndStatsAreRead() throws {
        let c = try FileChunk(Self.json(#"{"contentBase64":"aGVsbG8=","bytesRead":5,"eof":true}"#))
        #expect(c.data == Data("hello".utf8) && c.eof)
        #expect(throws: RPCError.self) { try FileChunk(Self.json(#"{"contentBase64":"%%%"}"#)) }
        let st = FileStat(Self.json(#"{"size":11139,"isDirectory":false,"mtime":1797000000000.5,"ctime":1}"#))
        #expect(st.size == 11139 && !st.isDirectory && st.mtime == 1797000000000.5)
        let pv = FilePreview(Self.json(#"{"content":"iVBO","isBinary":true,"isImage":true,"mimeType":"image/png"}"#))
        #expect(pv.isImage && pv.mimeType == "image/png")
    }

    @Test func aLapsedGrantIsToldApart() {
        #expect(FileParams.grantLost(RPCError(code: "terminal_file_grant_expired", message: "Grant expired")))
        #expect(FileParams.grantLost(RPCError(code: "runtime_error", message: "terminal_file_grant_stale")))
        #expect(!FileParams.grantLost(RPCError(code: "not_found", message: "ENOENT")))
    }
}
