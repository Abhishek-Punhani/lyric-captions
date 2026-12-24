import CryptoKit
import LyricsCore
import Foundation
import Network

/// What the extension reports about the web player.
struct PlayerState: Equatable, Sendable {
    var title: String, artist: String
    var duration: Double
    var second: Int
    var playing: Bool
    /// Seconds between the reading in the page and now.
    var age: Double

    /// Everything from the page is untrusted, so it is bounded and cleaned here.
    init?(json: Data, now: Date = Date()) {
        struct Wire: Decodable { var type: String; var title, artist: String?; var duration: Double?; var second: Int?; var playing: Bool?; var at: Double? }
        guard json.count <= PlayerLink.maxMessage, let w = try? JSONDecoder().decode(Wire.self, from: json), w.type == "state",
              let second = w.second, (0...86_400).contains(second) else { return nil }
        title = String(LRCParser.cleanText(w.title ?? "").prefix(200))
        artist = String(LRCParser.cleanText(w.artist ?? "").prefix(200))
        guard !title.isEmpty else { return nil }
        duration = min(max(w.duration ?? 0, 0), 86_400)
        self.second = second
        playing = w.playing ?? false
        age = w.at.map { min(max(now.timeIntervalSince1970 - $0 / 1000, 0), 2) } ?? 0
    }
}

enum PlayerButton: String, Sendable { case playpause, next, previous }

/// A WebSocket server that only this Mac can reach and only our extension may open.
@MainActor
final class PlayerLink {
    nonisolated static let port: UInt16 = 47823
    nonisolated static let maxMessage = 4096
    /// Fixed by the public key in extension/manifest.json. A web page cannot fake its Origin.
    nonisolated static let origin = "chrome-extension://ppdddeadfpmgjnomdgeblgpmemjjlink"

    /// Nil when the player or the browser has gone.
    var onState: ((PlayerState?) -> Void)?
    var onStatus: (() -> Void)?
    private(set) var isConnected = false { didSet { if isConnected != oldValue { onStatus?() } } }
    private(set) var problem: String? { didSet { onStatus?() } }
    private var listener: NWListener?
    private var client: NWConnection?
    private var waiting: [NWConnection] = []

    nonisolated static func accepts(_ headers: [(name: String, value: String)]) -> Bool {
        let origins = headers.filter { $0.name.lowercased() == "origin" }
        return origins.count == 1 && origins[0].value == origin
    }

    func start(port: UInt16 = PlayerLink.port) {
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = Self.maxMessage
        ws.setClientRequestHandler(.main) { _, headers in
            .init(status: Self.accepts(headers) ? .accept : .reject, subprotocol: nil)
        }
        let p = NWParameters.tcp
        p.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        p.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)
        p.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: p) else { problem = "Could not start the link to Chrome."; return }
        l.newConnectionHandler = { [weak self] c in MainActor.assumeIsolated { self?.take(c) } }
        l.stateUpdateHandler = { [weak self] s in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch s {
                case .ready: self.problem = nil
                case .failed, .waiting:
                    self.problem = "Port \(port) is in use. Is another copy running?"
                    self.listener?.cancel()
                    Task { try? await Task.sleep(for: .seconds(5)); self.start(port: port) }
                default: break
                }
            }
        }
        l.start(queue: .main)
        listener = l
    }

    func stop() { listener?.stateUpdateHandler = nil; listener?.cancel(); client?.cancel(); waiting.forEach { $0.cancel() } }

    func press(_ b: PlayerButton) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        client?.send(content: Data(#"{"press":"\#(b.rawValue)"}"#.utf8),
                     contentContext: .init(identifier: "press", metadata: [meta]), completion: .idempotent)
    }

    /// A refused connection can still look "ready" for a moment. So a new one only waits here, and
    /// takes over from the current one after its first valid message, which a refused one cannot send.
    private func take(_ c: NWConnection) {
        guard waiting.count < 8 else { return c.cancel() }
        waiting.append(c)
        c.stateUpdateHandler = { [weak self, weak c] s in
            MainActor.assumeIsolated {
                guard let self, let c else { return }
                switch s {
                case .ready: self.receive(c)
                case .failed, .cancelled: self.drop(c)
                default: break
                }
            }
        }
        c.start(queue: .main)
        Task { [weak self, weak c] in
            try? await Task.sleep(for: .seconds(5))
            if let self, let c, self.waiting.contains(where: { $0 === c }) { c.cancel(); self.drop(c) }
        }
    }

    private func adopt(_ c: NWConnection) {
        guard client !== c else { return }
        waiting.removeAll { $0 === c }
        let old = client
        client = c
        old?.cancel()
        isConnected = true
    }

    private func drop(_ c: NWConnection) {
        waiting.removeAll { $0 === c }
        guard client === c else { return }
        client = nil
        isConnected = false
        onState?(nil)
    }

    private func receive(_ c: NWConnection) {
        c.receiveMessage { [weak self, weak c] data, context, _, error in
            MainActor.assumeIsolated {
                guard let self, let c, self.client === c || self.waiting.contains(where: { $0 === c }) else { return }
                let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
                guard error == nil, let meta, meta.opcode != .close else { c.cancel(); return self.drop(c) }
                if let data, meta.opcode == .text {
                    if let s = PlayerState(json: data) { self.adopt(c); self.onState?(s) }
                    else if data == Data(#"{"type":"hello"}"#.utf8) { self.adopt(c) }
                    else if data == Data(#"{"type":"gone"}"#.utf8), self.client === c { self.onState?(nil) }
                }
                self.receive(c)
            }
        }
    }
}

extension PlayerLink {
    /// Chrome's rule: the first 16 bytes of the key's SHA-256, written with the letters a to p.
    nonisolated static func extensionID(publicKey: String) -> String? {
        guard let key = Data(base64Encoded: publicKey) else { return nil }
        return SHA256.hash(data: key).prefix(16).map { b in String(UnicodeScalar(97 + (b >> 4))) + String(UnicodeScalar(97 + (b & 15))) }.joined()
    }
}
