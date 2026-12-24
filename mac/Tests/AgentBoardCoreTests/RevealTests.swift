import Foundation
import Testing
@testable import AgentBoardCore

final class FakeTransport: RuntimeTransport, @unchecked Sendable {
    var sent: [Data] = []
    var endpoint: String?
    let frames: @Sendable (Data) -> [Data]
    init(_ frames: @escaping @Sendable (Data) -> [Data]) { self.frames = frames }
    func roundTrip(_ request: Data, endpoint: String, timeout: TimeInterval) throws -> [Data] {
        sent.append(request); self.endpoint = endpoint
        return frames(request)
    }
}

struct Failing: RuntimeTransport {
    func roundTrip(_ request: Data, endpoint: String, timeout: TimeInterval) throws -> [Data] { throw TransportError("This Mac could not connect to Orca (is it running?)") }
}

@Suite struct RevealTests {
    let s = fixtureSnapshot()
    let meta = RuntimeMetadata(endpoint: "/tmp/fake.sock", runtimeId: "r1", authToken: "SECRET-TOKEN")

    @Test func paneKeySplitsIntoTabAndLeaf() {
        let p = splitPaneKey("structured-agent-session-abc:leaf-1")
        #expect(p?.tabId == "structured-agent-session-abc" && p?.leafId == "leaf-1")
        let t = splitPaneKey("tab-9:leaf-2")
        #expect(t?.tabId == "tab-9" && t?.leafId == "leaf-2")
        #expect(splitPaneKey("nocolon") == nil && splitPaneKey(":x") == nil && splitPaneKey("x:") == nil)
    }

    @Test func targetForPairedServerUsesRuntimeHostId() {
        let w = ws(s, "payment-step")
        let t = revealTarget(workspace: w, agent: w.agents[0])
        #expect(t == RevealTarget(worktreeId: "repo-b-shop::/srv/work/payment-step", tabId: "structured-agent-session-c-pay",
                                  leafId: "leaf-c-pay", executionHostId: "runtime:env-1"))
        let l = ws(s, "key-rotation")
        #expect(revealTarget(workspace: l, agent: l.agents[0])?.executionHostId == "local")
        #expect(runtimeExecutionHostId(environmentId: "a b/c") == "runtime:a%20b%2Fc")
        var noPane = l.agents[0]; noPane.paneKey = nil
        #expect(revealTarget(workspace: l, agent: noPane) == nil)
    }

    @Test func requestEncoding() throws {
        let t = RevealTarget(worktreeId: "w::/p", tabId: "tab", leafId: "leaf", executionHostId: "runtime:e")
        let data = try RevealCodec.encode(id: "id-1", authToken: "tok", target: t)
        #expect(data.last == 0x0A)
        #expect(data.filter { $0 == 0x0A }.count == 1, "one line")
        let j = JSON.parse(data)!
        #expect(j["id"].string == "id-1" && j["authToken"].string == "tok" && j["method"].string == "terminal.reveal")
        #expect(j["params"]["worktreeId"].string == "w::/p" && j["params"]["tabId"].string == "tab")
        #expect(j["params"]["leafId"].string == "leaf" && j["params"]["executionHostId"].string == "runtime:e")
    }

    @Test func responseDecoding() {
        func ok(_ s: String) -> RevealOutcome { RevealCodec.decode(Data(s.utf8), expectedId: "i") }
        #expect(ok(#"{"id":"i","ok":true,"result":{"reveal":{"navigated":true}},"_meta":{"runtimeId":"r"}}"#) == .navigated)
        #expect(ok(#"{"id":"i","ok":true,"result":{"reveal":{"navigated":false,"reason":"no window"}}}"#) == .notNavigated("no window"))
        #expect(ok(#"{"id":"i","ok":false,"error":{"code":"unauthorized","message":"bad token"}}"#) == .failed(code: "unauthorized", message: "bad token"))
        if case .failed(let c, _) = ok(#"{"id":"other","ok":true,"result":{}}"#) { #expect(c == "invalid_runtime_response") } else { Issue.record("id mismatch") }
        if case .failed = ok("not json") {} else { Issue.record("garbage") }
        #expect(RevealCodec.isKeepalive(Data(#"{"_keepalive":true}"#.utf8)))
        #expect(!RevealCodec.isKeepalive(Data(#"{"id":"i","ok":true}"#.utf8)))
    }

    @Test func clientSendsRequestAndReadsReplyOverFakeSocket() async throws {
        let fake = FakeTransport { req in
            let id = JSON.parse(req)!["id"].string
            return [Data(#"{"_keepalive":true}"#.utf8), Data(#"{"id":"\#(id)","ok":true,"result":{"reveal":{"navigated":true}}}"#.utf8)]
        }
        let client = RevealClient(metadata: { meta }, transport: fake, makeId: { "req-1" })
        let w = ws(s, "payment-step")
        let out = await client.reveal(revealTarget(workspace: w, agent: w.agents[0])!)
        #expect(out == .navigated && out.summary == "reveal.navigated: true")
        #expect(fake.endpoint == "/tmp/fake.sock")
        let sent = JSON.parse(fake.sent[0])!
        #expect(sent["id"].string == "req-1" && sent["authToken"].string == "SECRET-TOKEN")
        #expect(sent["params"]["executionHostId"].string == "runtime:env-1")
    }

    @Test func clientReportsMissingRuntimeAndSocketErrors() async {
        let t = RevealTarget(worktreeId: "w", tabId: "t", leafId: "l", executionHostId: "local")
        let noRuntime = await RevealClient(metadata: { nil }, transport: Failing()).reveal(t)
        if case .failed(let c, _) = noRuntime { #expect(c == "runtime_unavailable") } else { Issue.record("no runtime") }
        let down = await RevealClient(metadata: { meta }, transport: Failing()).reveal(t)
        if case .failed(_, let m) = down { #expect(m.contains("could not connect")) } else { Issue.record("socket down") }
    }

    @Test func tokenNeverAppearsInDescriptions() {
        #expect(!"\(meta)".contains("SECRET-TOKEN"))
        #expect(!String(reflecting: meta).contains("SECRET-TOKEN"))
    }

    @Test func metadataLoadsUnixTransportAndToken() throws {
        let dir = NSTemporaryDirectory() + "ab-test-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = dir + "/orca-runtime.json"
        try Data(#"{"runtimeId":"r","transports":[{"kind":"websocket","endpoint":"ws://x"},{"kind":"unix","endpoint":"/tmp/s.sock"}],"authToken":"tkn"}"#.utf8)
            .write(to: URL(fileURLWithPath: path))
        let m = RuntimeMetadata.load(path: path)
        #expect(m?.endpoint == "/tmp/s.sock" && m?.runtimeId == "r")
        #expect(RuntimeMetadata.load(path: dir + "/missing.json") == nil)
    }

    @Test func realSocketRoundTripAgainstALocalListener() throws {
        // A throw-away Unix-socket server answering one request, to cover the POSIX transport.
        let dir = NSTemporaryDirectory() + "abs-\(Int.random(in: 0..<99999))"
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let path = dir + "/s.sock"
        #if canImport(Darwin)
        let streamType = SOCK_STREAM
#else
        let streamType = Int32(SOCK_STREAM.rawValue)
#endif
        let srv = socket(AF_UNIX, streamType, 0)
        var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { b in for (i, c) in bytes.enumerated() { b[i] = c }; b[bytes.count] = 0 }
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(srv, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        #expect(bound == 0)
        listen(srv, 1)
        let queue = DispatchQueue(label: "srv")
        queue.async {
            let c = accept(srv, nil, nil)
            var buf = [UInt8](repeating: 0, count: 4096)
            let n = read(c, &buf, buf.count)
            let req = Data(buf[0..<n])
            let id = JSON.parse(req)?["id"].string ?? ""
            let reply = "{\"_keepalive\":true}\n{\"id\":\"\(id)\",\"ok\":true,\"result\":{\"reveal\":{\"navigated\":true}}}\n"
            _ = reply.withCString { write(c, $0, strlen($0)) }
            close(c); close(srv)
        }
        let m = RuntimeMetadata(endpoint: path, runtimeId: nil, authToken: "t")
        let t = RevealTarget(worktreeId: "w", tabId: "t", leafId: "l", executionHostId: "local")
        let frames = try UnixSocketTransport().roundTrip(RevealCodec.encode(id: "abc", authToken: "t", target: t), endpoint: m.endpoint, timeout: 3)
        #expect(frames.count == 2)
        #expect(RevealCodec.decode(frames.last!, expectedId: "abc") == .navigated)
    }
}

@Suite struct WorkspaceFocusTests {
    @Test func placeholderTabOnTheWorkspacesHost() {
        let remote = BoardWorkspace(id: "CachyOS|x", host: "CachyOS", worktreeId: "repo::/p", environmentId: "env 1")
        let t = workspaceFocusTarget(remote)
        #expect(t?.worktreeId == "repo::/p" && t?.executionHostId == "runtime:env%201" && t?.tabId == "agent-board-focus")
        #expect(workspaceFocusTarget(BoardWorkspace(id: "Local|y", worktreeId: "r::/q"))?.executionHostId == "local")
        #expect(workspaceFocusTarget(BoardWorkspace(id: "Local|f", worktreeId: "f", floating: true)) == nil)
        #expect(workspaceFocusTarget(BoardWorkspace(id: "Local|z")) == nil)
    }
}
