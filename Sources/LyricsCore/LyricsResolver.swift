import Foundation

public enum LyricsResult: Equatable, Sendable {
    public enum Origin: String, Equatable, Sendable { case file, cache, lrclib }
    case synced(LyricSheet, Origin)
    case instrumental
    /// Lyrics exist but carry no times, so they cannot follow the music.
    case untimed
    case missing
    case hidden
    /// Nothing local, and online lookup is switched off.
    case onlineOff
    case failed(retryAfter: Date?)
}

/// Finds lyrics in order of trust: the user's own file, the cache, then LRCLIB if allowed.
public struct LyricsResolver: Sendable {
    public static let missingTTL = 24.0 * 3600
    private let store: LyricsStore
    private let client: LRCLIBClient
    private let onlineDelay: Duration
    private let now: @Sendable () -> Date
    private let preferLatin: Bool

    /// `onlineDelay` keeps songs that are skipped straight away from ever being sent.
    /// `preferLatin` picks, among versions that fit the song, one in English letters, then one that
    /// can be converted well to them, before any other.
    public init(store: LyricsStore, client: LRCLIBClient, preferLatin: Bool = false, onlineDelay: Duration = .milliseconds(600), now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.client = client
        self.onlineDelay = onlineDelay
        self.preferLatin = preferLatin
        self.now = now
    }

    /// `local` is text the user owns: a sidecar .lrc file or lyrics stored inside the song.
    public func resolve(_ track: Track, local: [String], online: Bool) async -> LyricsResult {
        let record = await store.load(track.lyricsKey)
        if record.hidden { return .hidden }
        for text in local { if let sheet = LRCParser.parse(text) { return .synced(sheet, .file) } }

        if let found = record.found, found.kind != .missing || now().timeIntervalSince(found.fetchedAt) < Self.missingTTL,
           !online || !needsComparing(found) {
            return Self.result(found, .cache)
        }
        guard online else { return .onlineOff }
        guard !track.title.isEmpty, !track.artist.isEmpty else { return .missing }

        do {
            try await Task.sleep(for: onlineDelay)
            let best = try await fetch(track, rejected: record.rejected)
            try Task.checkCancellation()
            var found = Self.found(best, at: now())
            if preferLatin { found.compared = true }
            let kept = found
            await store.update(track.lyricsKey) { $0.found = kept }
            return Self.result(found, .lrclib)
        } catch where record.found?.kind == .synced && !Task.isCancelled {
            return Self.result(record.found!, .cache) // The version we already have beats none.
        } catch LRCLIBError.rateLimited(let until) {
            return .failed(retryAfter: until)
        } catch {
            return .failed(retryAfter: nil) // Offline or a server fault: never cached as "missing".
        }
    }

    private func needsComparing(_ f: SongRecord.Found) -> Bool {
        preferLatin && f.kind == .synced && f.compared != true && Romanizer.ease(f.text ?? "") < 2
    }

    private func fetch(_ track: Track, rejected: Set<Int>) async throws -> LRCLIBRecord? {
        func fits(_ r: LRCLIBRecord) -> Double {
            rejected.contains(r.id) ? 0 : LyricsMatcher.score(track: track, title: r.trackName ?? "", artist: r.artistName ?? "", duration: r.duration ?? 0)
        }
        // Even an exact lookup is checked: the data is crowd-sourced.
        let exact = try await client.exact(track)
        if let exact, fits(exact) >= LyricsMatcher.acceptance, exact.isTimed || exact.instrumental == true,
           !preferLatin || exact.instrumental == true || Romanizer.ease(exact.syncedLyrics ?? "") == 2 { return exact }

        let results = try await client.search(title: Normalize.searchableTitle(track.title), artist: track.artist)
        let all = results + (exact.map { e in results.contains { $0.id == e.id } ? [] : [e] } ?? [])
        let good = all.map { ($0, fits($0)) }.filter { $0.1 >= LyricsMatcher.acceptance }
        let timed = good.filter { $0.0.isTimed }
        func rank(_ r: (LRCLIBRecord, Double)) -> (Int, Double) { (preferLatin ? Romanizer.ease(r.0.syncedLyrics ?? "") : 0, r.1) }
        return (timed.isEmpty ? good : timed).max { rank($0) < rank($1) }?.0
    }

    static func found(_ r: LRCLIBRecord?, at date: Date) -> SongRecord.Found {
        guard let r else { return .init(kind: .missing, text: nil, lrclibID: nil, fetchedAt: date) }
        if let synced = r.syncedLyrics, r.isTimed { return .init(kind: .synced, text: synced, lrclibID: r.id, fetchedAt: date) }
        if r.instrumental == true { return .init(kind: .instrumental, text: nil, lrclibID: r.id, fetchedAt: date) }
        // Untimed text is not shown, so it is not kept.
        if r.plainLyrics?.isEmpty == false { return .init(kind: .plain, text: nil, lrclibID: r.id, fetchedAt: date) }
        return .init(kind: .missing, text: nil, lrclibID: nil, fetchedAt: date)
    }

    static func result(_ f: SongRecord.Found, _ origin: LyricsResult.Origin) -> LyricsResult {
        switch f.kind {
        case .synced: return f.text.flatMap(LRCParser.parse).map { .synced($0, origin) } ?? .missing
        case .plain: return .untimed
        case .instrumental: return .instrumental
        case .missing: return .missing
        }
    }
}

extension LRCLIBRecord {
    var isTimed: Bool { syncedLyrics.flatMap(LRCParser.parse) != nil }
}
