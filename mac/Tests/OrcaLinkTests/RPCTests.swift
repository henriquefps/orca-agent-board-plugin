import Foundation
import Testing
@testable import OrcaLink

@Suite struct RPCTests {
    final class Box<T> { var items: [T] = [] }

    @Test func requestsAreSerializedLikeOrcasClients() {
        let r = JSONText.decodeObject(RPCFrame.request(id: "1", deviceToken: "t", method: "repo.list", params: nil))!
        #expect(Set(r.keys) == ["id", "deviceToken", "method"]) // params left out when nil
        let p = JSONText.decodeObject(RPCFrame.request(id: "2", deviceToken: "t", method: "worktree.ps", params: ["limit": 5]))!
        #expect((p["params"] as? [String: Any])?["limit"] as? Int == 5)
    }

    @Test func parsesEnvelopesTolerantly() {
        guard case .keepalive = RPCFrame.parse(#"{"_keepalive":true}"#) else { Issue.record("keepalive"); return }
        guard case .envelope(let ok) = RPCFrame.parse(#"{"id":"a","ok":true,"result":{"x":1},"_meta":{"runtimeId":"r"},"newField":9}"#) else { Issue.record("ok"); return }
        #expect(ok.ok && ok.result["x"].int == 1 && ok.runtimeId == "r" && !ok.streaming)
        guard case .envelope(let err) = RPCFrame.parse(#"{"id":"b","ok":false,"error":{"code":"forbidden","message":"no"}}"#) else { Issue.record("err"); return }
        #expect(err.error?.code == "forbidden")
        for bad in ["[]", #"{"ok":true}"#, #"{"id":"c","ok":"yes"}"#, #"{"id":"c","ok":false}"#, "nope"] {
            guard case .invalid = RPCFrame.parse(bad) else { Issue.record("should be invalid: \(bad)"); continue }
        }
    }

    @Test func routesRepliesAndStreamsById() {
        let router = RPCRouter()
        let unary = Box<Result<RPCEnvelope, RPCError>>()
        let stream = Box<RPCRouter.StreamItem>()
        router.expectReply("u1") { unary.items.append($0) }
        router.expectStream("s1") { stream.items.append($0) }

        router.handle(#"{"id":"s1","ok":true,"streaming":true,"result":{"type":"snapshot","n":1}}"#)
        router.handle(#"{"_keepalive":true}"#)
        router.handle(#"{"id":"u1","ok":true,"result":{"done":true}}"#)
        router.handle(#"{"id":"s1","ok":true,"streaming":true,"result":{"type":"status","n":2}}"#)
        router.handle(#"{"id":"zzz","ok":true,"result":null}"#)
        router.handle(#"{"id":"s1","ok":true,"streaming":true,"result":{"type":"end"}}"#)
        router.handle(#"{"id":"s1","ok":true,"streaming":true,"result":{"type":"status","n":3}}"#) // after end: stray

        #expect(unary.items.count == 1)
        if case .success(let e) = unary.items[0] { #expect(e.result["done"].isTrue) } else { Issue.record("unary failed") }
        #expect(stream.items.count == 4) // snapshot, status, end frame, .end
        if case .frame(let j) = stream.items[0] { #expect(j["n"].int == 1) } else { Issue.record("frame 0") }
        guard case .end = stream.items[3] else { Issue.record("no end"); return }
        #expect(router.keepalives == 1 && router.strays == 2 && router.pendingCount == 0)
    }

    @Test func streamErrorsAndImmediateRepliesEndTheStream() {
        let router = RPCRouter()
        let a = Box<RPCRouter.StreamItem>(), b = Box<RPCRouter.StreamItem>()
        router.expectStream("a") { a.items.append($0) }
        router.expectStream("b") { b.items.append($0) }
        router.handle(#"{"id":"a","ok":false,"error":{"code":"structured_agent_session_unsupported","message":"x"}}"#)
        router.handle(#"{"id":"b","ok":true,"result":null}"#) // returned without streaming
        if case .failed(let e) = a.items.first { #expect(e.code == "structured_agent_session_unsupported") } else { Issue.record("a") }
        guard b.items.count == 1, case .end = b.items[0] else { Issue.record("b"); return }
        #expect(router.pendingCount == 0)
    }

    @Test func failAllEndsEverything() {
        let router = RPCRouter()
        let u = Box<Result<RPCEnvelope, RPCError>>(), s = Box<RPCRouter.StreamItem>()
        router.expectReply("1") { u.items.append($0) }
        router.expectStream("2") { s.items.append($0) }
        router.failAll(.closed("gone"))
        if case .failure(let e) = u.items.first { #expect(e.code == "remote_runtime_unavailable") } else { Issue.record("u") }
        guard case .failed = s.items.first else { Issue.record("s"); return }
        #expect(router.pendingCount == 0)
    }

    @Test func stagedRepliesAreJoinedByUTF16Offsets() async throws {
        // A reply with non-BMP characters: offsets count UTF-16 units, as JavaScript does.
        let full = #"{"id":"req","ok":true,"result":{"text":"🙂🙂🙂 olá"},"_meta":{"runtimeId":"r"}}"#
        let units = Array(full.utf16)
        let cut = 30 // inside the string, after whole surrogate pairs
        let parts = [String(utf16CodeUnits: Array(units[0..<cut]), count: cut),
                     String(utf16CodeUnits: Array(units[cut...]), count: units.count - cut)]
        let seen = Box<Int>()
        let handle = LinkJSON(["replyId": "r1", "length": units.count])
        let result = try await StagedReply.read(handle: handle, requestId: "req") { id, offset in
            #expect(id == "r1")
            seen.items.append(offset)
            return LinkJSON(["text": offset == 0 ? parts[0] : parts[1]])
        }
        #expect(seen.items == [0, cut])
        #expect(result["text"].string == "🙂🙂🙂 olá")
        await #expect(throws: RPCError.self) {
            _ = try await StagedReply.read(handle: handle, requestId: "other") { _, o in LinkJSON(["text": o == 0 ? parts[0] : parts[1]]) }
        }
        await #expect(throws: RPCError.self) {
            _ = try await StagedReply.read(handle: LinkJSON(["replyId": "r", "length": 0]), requestId: "req") { _, _ in LinkJSON(nil) }
        }
    }

    @Test func compressedFramesInflate() throws {
        let frame = CompressedFrame.encode(.text(""), gzipped: V.gzipReply, inflatedLength: V.gzipReplyLength)
        guard case .text(let t)? = try CompressedFrame.inflate(frame) else { Issue.record("not text"); return }
        #expect(t.utf8.count == V.gzipReplyLength)
        guard case .envelope(let env) = RPCFrame.parse(t) else { Issue.record("not an envelope"); return }
        #expect(env.id == "x" && env.result["text"].string.hasPrefix("héllo"))
        // Other binary frames pass through.
        #expect(try CompressedFrame.inflate([0x74, 1, 2, 3, 4, 5, 6]) == nil)
        #expect(try CompressedFrame.inflate([0x7a, 9, 0, 0, 0, 0]) == nil)
    }

    @Test func corruptCompressedFramesThrow() {
        var crc = V.gzipReply
        crc[crc.count - 8] ^= 1
        #expect(throws: CompressedFrame.Failure.self) { try CompressedFrame.inflate(CompressedFrame.encode(.text(""), gzipped: crc, inflatedLength: V.gzipReplyLength)) }
        #expect(throws: CompressedFrame.Failure.self) { try CompressedFrame.inflate(CompressedFrame.encode(.text(""), gzipped: V.gzipReply, inflatedLength: 100)) }
        #expect(throws: CompressedFrame.Failure.self) { try CompressedFrame.inflate(CompressedFrame.encode(.text(""), gzipped: V.gzipReply, inflatedLength: 5 * 1024 * 1024)) }
        #expect(throws: CompressedFrame.Failure.self) { try CompressedFrame.inflate(CompressedFrame.encode(.text(""), gzipped: [1, 2, 3], inflatedLength: 3)) }
    }

    @Test func crc32KnownValue() {
        #expect(CRC32.checksum(Bytes.utf8("123456789")) == 0xCBF4_3926)
    }
}
