#if !canImport(Network)
import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix
import NIOWebSocket

typealias PlatformTransport = NIOTransport

/// Linux: a SwiftNIO WebSocket client (RFC 6455 over a plain TCP socket). It reports the host's close code exactly
/// (Orca's 4001 for a refused hello drives the cipher fallback), answers pings, sends masked pings for the keepalive
/// and reassembles fragmented messages. `ws://` only: Orca hosts listen on plain WebSocket and E2EE protects the frames.
final class NIOTransport: SocketTransport {
    private static let group = MultiThreadedEventLoopGroup.singleton
    private var channel: Channel?
    private var queue: DispatchQueue?
    private var onEvent: ((SocketEvent) -> Void)?
    private var cancelled = false

    func start(url: URL, maxMessageSize: Int, queue: DispatchQueue, onEvent: @escaping (SocketEvent) -> Void) {
        self.queue = queue
        self.onEvent = onEvent
        guard url.scheme?.lowercased() == "ws", let host = url.host, !host.isEmpty else {
            return emit(.failed("only ws:// endpoints are supported on Linux (\(url.scheme ?? "no scheme"))"))
        }
        let port = url.port ?? 80
        var path = url.path.isEmpty ? "/" : url.path
        if let q = url.query { path += "?" + q }
        let hostHeader = url.port.map { "\(host):\($0)" } ?? host
        let bootstrap = ClientBootstrap(group: Self.group)
            .channelInitializer { [weak self] ch in
                let request = UpgradeRequest(host: hostHeader, path: path, transport: self)
                let upgrader = NIOWebSocketClientUpgrader(maxFrameSize: maxMessageSize, automaticErrorHandling: false) { ch, _ in
                    ch.pipeline.addHandler(FrameHandler(transport: self, maxMessageSize: maxMessageSize)).map { self?.emit(.open) }
                }
                let config: NIOHTTPClientUpgradeConfiguration = (upgraders: [upgrader], completionHandler: { _ in
                    ch.pipeline.removeHandler(request, promise: nil)
                })
                return ch.pipeline.addHTTPClientHandlers(withClientUpgrade: config).flatMap { ch.pipeline.addHandler(request) }
            }
        bootstrap.connect(host: host, port: port).whenComplete { [weak self] result in
            switch result {
            case .success(let ch):
                queue.async {
                    guard let self, !self.cancelled else { ch.close(promise: nil); return }
                    self.channel = ch
                }
            case .failure(let e):
                self?.emit(.failed(String(describing: e)))
            }
        }
    }

    /// From any thread: hops to the connection's queue, dropped after `cancel()`.
    fileprivate func emit(_ ev: SocketEvent) {
        queue?.async { [weak self] in
            guard let self, !self.cancelled else { return }
            self.onEvent?(ev)
        }
    }

    private func write(_ opcode: WebSocketOpcode, _ bytes: [UInt8]) {
        guard let ch = channel else { return }
        let frame = WebSocketFrame(fin: true, opcode: opcode, maskKey: .random(), data: ch.allocator.buffer(bytes: bytes))
        ch.writeAndFlush(frame).whenFailure { [weak self] e in self?.emit(.failed(String(describing: e))) }
    }

    func send(text: String) { write(.text, Array(text.utf8)) }

    func ping() { write(.ping, []) }

    func close(code: Int) {
        let c = UInt16(clamping: code)
        write(.connectionClose, [UInt8(c >> 8), UInt8(c & 0xff)])
    }

    func cancel() {
        cancelled = true
        channel?.close(promise: nil)
        channel = nil
    }
}

/// Sends the HTTP upgrade request (the upgrader adds the WebSocket headers); a reply that is not 101 fails the dial.
private final class UpgradeRequest: ChannelInboundHandler, RemovableChannelHandler {
    typealias InboundIn = HTTPClientResponsePart
    typealias OutboundOut = HTTPClientRequestPart
    let host: String, path: String
    weak var transport: NIOTransport?
    init(host: String, path: String, transport: NIOTransport?) { self.host = host; self.path = path; self.transport = transport }

    func channelActive(context: ChannelHandlerContext) {
        var headers = HTTPHeaders()
        headers.add(name: "Host", value: host)
        headers.add(name: "Content-Length", value: "0")
        context.write(wrapOutboundOut(.head(HTTPRequestHead(version: .http1_1, method: .GET, uri: path, headers: headers))), promise: nil)
        context.writeAndFlush(wrapOutboundOut(.end(nil)), promise: nil)
        context.fireChannelActive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        if case .head(let head) = unwrapInboundIn(data) {
            transport?.emit(.failed("the host refused the WebSocket upgrade (HTTP \(head.status.code))"))
            context.close(promise: nil)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        transport?.emit(.closed(code: nil))
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        transport?.emit(.failed("WebSocket upgrade failed: \(error)"))
        context.close(promise: nil)
    }
}

/// Frames after the upgrade: text and binary messages (reassembled), pings answered, pongs and close codes reported.
private final class FrameHandler: ChannelInboundHandler {
    typealias InboundIn = WebSocketFrame
    typealias OutboundOut = WebSocketFrame
    weak var transport: NIOTransport?
    let maxMessageSize: Int
    private var partial: (opcode: WebSocketOpcode, bytes: [UInt8])?
    private var closed = false
    init(transport: NIOTransport?, maxMessageSize: Int) { self.transport = transport; self.maxMessageSize = maxMessageSize }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let frame = unwrapInboundIn(data)
        var payload = frame.unmaskedData
        let bytes = payload.readBytes(length: payload.readableBytes) ?? []
        switch frame.opcode {
        case .text, .binary:
            if frame.fin { deliver(frame.opcode, bytes) } else { partial = (frame.opcode, bytes) }
        case .continuation:
            guard var p = partial else { return fail(context, "continuation frame without a message") }
            p.bytes += bytes
            guard p.bytes.count <= maxMessageSize else { return fail(context, "message larger than \(maxMessageSize) bytes") }
            if frame.fin { partial = nil; deliver(p.opcode, p.bytes) } else { partial = p }
        case .ping:
            let pong = WebSocketFrame(fin: true, opcode: .pong, maskKey: .random(), data: context.channel.allocator.buffer(bytes: bytes))
            context.writeAndFlush(wrapOutboundOut(pong), promise: nil)
        case .pong:
            transport?.emit(.pong)
        case .connectionClose:
            closed = true
            let code = bytes.count >= 2 ? Int(bytes[0]) << 8 | Int(bytes[1]) : nil
            transport?.emit(.closed(code: code))
            context.close(promise: nil)
        default:
            break
        }
    }

    private func deliver(_ opcode: WebSocketOpcode, _ bytes: [UInt8]) {
        if opcode == .text { transport?.emit(.text(String(decoding: bytes, as: UTF8.self))) } else { transport?.emit(.binary(bytes)) }
    }

    private func fail(_ context: ChannelHandlerContext, _ why: String) {
        transport?.emit(.failed(why))
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        if !closed { transport?.emit(.closed(code: nil)) }
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        fail(context, String(describing: error))
    }
}
#endif
