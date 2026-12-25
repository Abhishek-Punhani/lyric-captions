import CryptoKit
import Foundation

/// What is remembered about one song: the found lyrics and the user's corrections.
public struct SongRecord: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case synced, plain, instrumental, missing }
    public struct Found: Codable, Equatable, Sendable {
        public var kind: Kind
        public var text: String?
        public var lrclibID: Int?
        public var fetchedAt: Date
        /// True when versions in every alphabet were compared. Nil in files from before that existed.
        public var compared: Bool?
    }
    public var found: Found?
    /// Seconds. Positive shows lines earlier.
    public var offset = 0.0
    /// LRCLIB records the user marked as wrong for this song.
    public var rejected: Set<Int> = []
    public var hidden = false

    public init() {}
}

/// One small JSON file per song in the app's container. File names are hashes, but the contents
/// show what was played, so the folder is private to the user and can be cleared in Settings.
public actor LyricsStore {
    public static let maxSongs = 500
    private let folder: URL
    private var sinceTrim = 0

    public init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func url(_ key: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name).appendingPathExtension("json")
    }

    /// A missing or damaged file is the same as no record.
    public func load(_ key: String) -> SongRecord {
        guard let data = try? Data(contentsOf: url(key)) else { return SongRecord() }
        return (try? JSONDecoder().decode(SongRecord.self, from: data)) ?? SongRecord()
    }

    public func update(_ key: String, _ change: @Sendable (inout SongRecord) -> Void) {
        var record = load(key)
        change(&record)
        guard let data = try? JSONEncoder().encode(record) else { return }
        let file = url(key)
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        sinceTrim += 1
        if sinceTrim >= 25 { sinceTrim = 0; trim() }
    }

    public func clear() {
        for file in files() { try? FileManager.default.removeItem(at: file) }
    }

    public func count() -> Int { files().count }

    func trim(to limit: Int = LyricsStore.maxSongs) {
        func modified(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let all = files().map { ($0, modified($0)) }.sorted { $0.1 < $1.1 }
        for (file, _) in all.dropLast(limit) { try? FileManager.default.removeItem(at: file) }
    }

    private func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension == "json" }
    }
}
