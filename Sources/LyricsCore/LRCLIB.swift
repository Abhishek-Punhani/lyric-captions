import Foundation

public struct LRCLIBRecord: Codable, Equatable, Sendable {
    public var id: Int
    public var trackName: String?
    public var artistName: String?
    public var duration: Double?
    public var instrumental: Bool?
    public var plainLyrics: String?
    public var syncedLyrics: String?
}

public protocol HTTPTransport: Sendable {
    func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Real network access: no cookies, no credential store, no URL cache, no redirects, bounded size.
public final class SecureTransport: NSObject, HTTPTransport, URLSessionTaskDelegate {
    static let maxResponse = 4 * 1024 * 1024
    private let session: URLSession

    public override init() {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.urlCache = nil
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 20
        c.tlsMinimumSupportedProtocolVersion = .TLSv12
        c.waitsForConnectivity = false
        session = URLSession(configuration: c)
    }

    public func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request, delegate: self)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.expectedContentLength <= Int64(Self.maxResponse) else { throw URLError(.dataLengthExceedsMaximum) }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > Self.maxResponse { throw URLError(.dataLengthExceedsMaximum) }
        }
        return (data, http)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest) async -> URLRequest? { nil }
}

public enum LRCLIBError: Error, Equatable { case rateLimited(until: Date), http(Int), badResponse }

/// Client for LRCLIB's documented public API. One request at a time, spaced out, and silent for as
/// long as the server asks, as its documentation requires.
public actor LRCLIBClient {
    static let base = URL(string: "https://lrclib.net")!
    static let spacing = 0.3

    private let transport: any HTTPTransport
    private let userAgent: String
    private let now: @Sendable () -> Date
    private var quietUntil = Date.distantPast
    private var tail: Task<Void, Never>?

    public init(transport: any HTTPTransport, userAgent: String, now: @escaping @Sendable () -> Date = { Date() }) {
        self.transport = transport
        self.userAgent = userAgent
        self.now = now
    }

    /// Exact lookup by title, artist, album and length. Nil when LRCLIB has no such record.
    public func exact(_ track: Track) async throws -> LRCLIBRecord? {
        var items = [URLQueryItem(name: "track_name", value: track.title), URLQueryItem(name: "artist_name", value: track.artist)]
        if !track.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: track.album)) }
        if (1...3600).contains(track.duration.rounded()) {
            items.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }
        guard let data = try await request("/api/get", items) else { return nil }
        guard let record = try? JSONDecoder().decode(LRCLIBRecord.self, from: data) else { throw LRCLIBError.badResponse }
        return record
    }

    public func search(title: String, artist: String) async throws -> [LRCLIBRecord] {
        let items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        guard let data = try await request("/api/search", items) else { return [] }
        guard let records = try? JSONDecoder().decode([LRCLIBRecord].self, from: data) else { throw LRCLIBError.badResponse }
        return records
    }

    static func url(_ path: String, _ items: [URLQueryItem]) -> URL {
        var c = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        c.path = path
        c.queryItems = items
        // URLComponents leaves "+" alone, but servers read it as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }

    private func request(_ path: String, _ items: [URLQueryItem]) async throws -> Data? {
        // Queue behind the previous request, including its spacing delay.
        let previous = tail
        let (done, finish) = AsyncStream<Never>.makeStream()
        tail = Task { for await _ in done {} }
        defer {
            Task { try? await Task.sleep(for: .seconds(Self.spacing)); finish.finish() }
        }
        await previous?.value
        try Task.checkCancellation()
        guard now() >= quietUntil else { throw LRCLIBError.rateLimited(until: quietUntil) }

        var r = URLRequest(url: Self.url(path, items))
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.get(r)
        switch response.statusCode {
        case 200: return data
        case 404: return nil
        case 429, 503:
            let asked = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60
            let wait = min(max(asked, 1), 86_400) * Double.random(in: 1...1.3)
            quietUntil = now().addingTimeInterval(wait)
            throw LRCLIBError.rateLimited(until: quietUntil)
        default: throw LRCLIBError.http(response.statusCode)
        }
    }
}
