import Foundation

/// Decides whether a lyrics record belongs to the playing track. Showing nothing is better than
/// showing another song's words, so any hard mismatch rejects the record.
public enum LyricsMatcher {
    public static let acceptance = 0.8
    /// LRCLIB uses 2 s for exact lookups. Search results get slightly more room for encoder padding.
    public static let maxDurationGap = 4.0

    public static func score(track: Track, title: String, artist: String, duration: Double) -> Double {
        let a = Normalize.title(track.title), b = Normalize.title(title)
        guard a.versions == b.versions else { return 0 }
        let titleScore = Normalize.similarity(a.base, b.base)
        guard titleScore >= 0.75 else { return 0 }

        let artistScore = Self.artistScore(track.artist, artist)
        guard artistScore >= 0.6 else { return 0 }

        // Timed lyrics from a recording of another length drift, however well the names match.
        guard track.duration > 0, duration > 0 else { return 0.5 * titleScore + 0.3 * artistScore }
        let gap = abs(track.duration - duration)
        guard gap <= maxDurationGap else { return 0 }
        return 0.5 * titleScore + 0.3 * artistScore + 0.2 * (1 - gap / maxDurationGap)
    }

    /// Best pairing of any credited artist, so "A & B" matches "A feat. B" and "A".
    static func artistScore(_ a: String, _ b: String) -> Double { artistScore(Credits(a), Credits(b)) }

    /// An artist field, as a whole and split into the people it names.
    struct Credits: Equatable, Sendable {
        let whole: Normalize.Pairs
        let each: [Normalize.Pairs]
        init(_ raw: String) {
            whole = .init(Normalize.fold(raw))
            each = Normalize.artists(raw).map { .init($0) }
        }
    }

    static func artistScore(_ a: Credits, _ b: Credits) -> Double {
        var best = Normalize.similarity(a.whole, b.whole)
        for p in a.each { for q in b.each { best = max(best, Normalize.similarity(p, q)) } }
        return best
    }
}
