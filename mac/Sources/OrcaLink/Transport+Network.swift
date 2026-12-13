#if canImport(Network)
import Foundation
import Network

typealias PlatformTransport = NetworkTransport

/// Network.framework WebSocket (`NWProtocolWebSocket`, automatic pong replies). Not subject to App Transport Security,
/// so `ws://` to a LAN or Tailscale address works from the app without ATS exceptions.
final class NetworkTransport: SocketTransport {
    private var nw: NWConnection?
    private var queue: DispatchQueue?
    private var onEvent: ((SocketEvent) -> Void)?
    private var cancelled = false

    func start(url: URL, maxMessageSize: Int, queue: DispatchQueue, onEvent: @escaping (SocketEvent) -> Void) {
        self.queue = queue
        self.onEvent = onEvent
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = maxMessageSize
        let params: NWParameters = url.scheme?.lowercased() == "wss" ? .tls : .tcp
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        let conn = NWConnection(to: .url(url), using: params)
        nw = conn
        conn.stateUpdateHandler = { [weak self] st in self?.onState(st) }
        conn.start(queue: queue)
    }

    private func emit(_ ev: SocketEvent) {
        guard !cancelled else { return }
        onEvent?(ev)
    }

    private func onState(_ st: NWConnection.State) {
        switch st {
        case .ready:
            emit(.open)
            receiveNext()
        case .waiting(let err):
            emit(.failed(err.debugDescription))
        case .failed(let err):
            emit(.failed(err.debugDescription))
        case .cancelled:
            emit(.closed(code: nil))
        default:
            break
        }
    }

    private func receiveNext() {
        nw?.receiveMessage { [weak self] data, context, isComplete, error in
            guard let self else { return }
            if let error {
                self.emit(.failed(error.debugDescription))
                return
            }
            let md = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            let bytes = data ?? Data()
            switch md?.opcode {
            case .text?:
                self.emit(.text(String(decoding: bytes, as: UTF8.self)))
            case .binary?:
                self.emit(.binary([UInt8](bytes)))
            case .close?:
                self.emit(.closed(code: md.map { Self.closeCode($0.closeCode) } ?? nil))
                return
            default:
                if data == nil, isComplete, md == nil {
                    self.emit(.closed(code: nil))
                    return
                }
            }
            if !self.cancelled { self.receiveNext() }
        }
    }

    static func closeCode(_ c: NWProtocolWebSocket.CloseCode) -> Int {
        switch c {
        case .protocolCode(let p): return Int(p.rawValue)
        case .applicationCode(let v): return Int(v)
        case .privateCode(let v): return Int(v)
        @unknown default: return -1
        }
    }

    func send(text: String) {
        let md = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "text", metadata: [md])
        nw?.send(content: Data(text.utf8), contentContext: ctx, isComplete: true, completion: .contentProcessed { [weak self] err in
            if let err { self?.emit(.failed(err.debugDescription)) }
        })
    }

    func ping() {
        guard let queue else { return }
        let md = NWProtocolWebSocket.Metadata(opcode: .ping)
        md.setPongHandler(queue) { [weak self] err in if err == nil { self?.emit(.pong) } }
        let ctx = NWConnection.ContentContext(identifier: "ping", metadata: [md])
        nw?.send(content: Data(), contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    func close(code: Int) {
        let md = NWProtocolWebSocket.Metadata(opcode: .close)
        md.closeCode = code == 1000 ? .protocolCode(.normalClosure) : .applicationCode(UInt16(clamping: code))
        let ctx = NWConnection.ContentContext(identifier: "close", metadata: [md])
        nw?.send(content: nil, contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    func cancel() {
        cancelled = true
        nw?.stateUpdateHandler = nil
        nw?.cancel()
    }
}
#endif
