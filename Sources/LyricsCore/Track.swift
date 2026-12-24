import Foundation

public struct Track: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var artist: String
    public var album: String
    /// Seconds. Zero when unknown (radio streams, damaged files).
    public var duration: Double

    public init(id: String, title: String, artist: String, album: String = "", duration: Double = 0) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }

    /// Key for cached lyrics and per-song settings. Uses metadata instead of `id` so the same
    /// recording shares one entry however it is played.
    public var lyricsKey: String {
        [Normalize.fold(title), Normalize.fold(artist), Normalize.fold(album), String(Int(duration.rounded()))]
            .joined(separator: "\u{1F}")
    }
}
