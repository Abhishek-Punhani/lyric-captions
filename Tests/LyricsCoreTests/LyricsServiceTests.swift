import Foundation
import os
import Testing
@testable import LyricsCore

/// Answers from a script and records requests. No test touches the network.
final class FakeTransport: HTTPTransport {
    struct Reply: Sendable { var status = 200; var body = "null"; var headers: [String: String] = [:]; var error: URLError? }
    private let state: OSAllocatedUnfairLock<(replies: [String: Reply], log: [URLRequest])>
    init(_ replies: [String: Reply]) { state = .init(initialState: (replies, [])) }
    var log: [URLRequest] { state.withLock { $0.log } }
    func set(_ path: String, _ r: Reply) { state.withLock { $0.replies[path] = r } }
    func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let r = state.withLock { s in s.log.append(request); return s.replies[request.url!.path] ?? Reply(status: 404) }
        if let e = r.error { throw e }
        return (Data(r.body.utf8), HTTPURLResponse(url: request.url!, statusCode: r.status, httpVersion: nil, headerFields: r.headers)!)
    }
}

private func record(_ id: Int, _ title: String = "Paper Lanterns", _ artist: String = "Marlo Quill", _ duration: Double = 200, synced: String? = "[00:01.00]line") -> String {
    let s = synced.map { "\"\($0)\"" } ?? "null"
    return #"{"id":\#(id),"trackName":"\#(title)","artistName":"\#(artist)","duration":\#(duration),"instrumental":false,"plainLyrics":"line","syncedLyrics":\#(s)}"#
}

@Suite struct LyricsServiceTests {
    let song = Track(id: "1", title: "Paper Lanterns", artist: "Marlo Quill", album: "Harbour", duration: 200)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lyrics-tests-\(UUID().uuidString)")

    private func make(_ t: FakeTransport, now: @escaping @Sendable () -> Date = { Date() }) -> (LyricsResolver, LyricsStore) {
        let store = LyricsStore(folder: folder)
        return (LyricsResolver(store: store, client: LRCLIBClient(transport: t, userAgent: "LyricCaptions/test", now: now), onlineDelay: .zero, now: now), store)
    }

    @Test func fetchesOnceThenWorksOffline() async {
        let t = FakeTransport(["/api/get": .init(body: record(7))])
        let (r, _) = make(t)
        let sheet = LyricSheet(lines: [.init(time: 1, text: "line")])
        #expect(await r.resolve(song, local: [], online: true) == .synced(sheet, .lrclib))
        t.set("/api/get", .init(error: URLError(.notConnectedToInternet)))
        #expect(await r.resolve(song, local: [], online: true) == .synced(sheet, .cache))
        #expect(await r.resolve(song, local: [], online: false) == .synced(sheet, .cache))
        #expect(t.log.count == 1)
    }

    @Test func sendsOnlyTheDocumentedFieldsAndEscapesThem() async throws {
        let t = FakeTransport([:])
        let odd = Track(id: "secret-id", title: "A&B=C + D?#/é", artist: "X;Y", album: "", duration: 61.4)
        _ = await make(t).0.resolve(odd, local: [], online: true)
        let first = try #require(t.log.first)
        #expect(first.url?.host == "lrclib.net" && first.url?.scheme == "https")
        #expect(first.value(forHTTPHeaderField: "User-Agent") == "LyricCaptions/test")
        let query = try #require(first.url?.query(percentEncoded: true))
        #expect(!query.contains("+") && !query.contains("#") && !query.contains("secret"))
        let items = try #require(URLComponents(url: first.url!, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items == [.init(name: "track_name", value: "A&B=C + D?#/é"), .init(name: "artist_name", value: "X;Y"), .init(name: "duration", value: "61")])
    }

    @Test func offMeansNoRequest() async {
        let t = FakeTransport(["/api/get": .init(body: record(7))])
        #expect(await make(t).0.resolve(song, local: [], online: false) == .onlineOff)
        #expect(t.log.isEmpty)
    }

    @Test func ownFileWinsWithoutARequest() async {
        let t = FakeTransport(["/api/get": .init(body: record(7))])
        let got = await make(t).0.resolve(song, local: ["untimed words", "[00:03.00]mine"], online: true)
        #expect(got == .synced(LyricSheet(lines: [.init(time: 3, text: "mine")]), .file))
        #expect(t.log.isEmpty)
    }

    @Test func wrongExactAnswerIsRefused() async {
        let t = FakeTransport(["/api/get": .init(body: record(7, "Another Song")), "/api/search": .init(body: "[]")])
        #expect(await make(t).0.resolve(song, local: [], online: true) == .missing)
    }

    @Test func searchPicksTheBestAcceptableRecord() async {
        let t = FakeTransport(["/api/search": .init(body: "[\(record(1, "Paper Lanterns (Live)")),\(record(2, duration2: 203)),\(record(3, synced: nil)),\(record(4, synced: "[00:02.00]best"))]")])
        #expect(await make(t).0.resolve(song, local: [], online: true) == .synced(LyricSheet(lines: [.init(time: 2, text: "best")]), .lrclib))
    }

    @Test func readableAlphabetWinsAndOldChoicesAreLookedAtAgain() async {
        let urdu = record(1, synced: "[00:01.00]آج صبح"), hindi = record(2, synced: "[00:01.00]आज सुबह"), latin = record(3, synced: "[00:01.00]aaj subah")
        func text(_ r: LyricsResult) -> String? { if case .synced(let s, _) = r { s.lines[0].text } else { nil } }
        let t = FakeTransport(["/api/get": .init(body: urdu), "/api/search": .init(body: "[\(urdu),\(hindi)]")])
        let (plain, store) = make(t)
        let picky = LyricsResolver(store: store, client: LRCLIBClient(transport: t, userAgent: "x"), preferLatin: true, onlineDelay: .zero)
        #expect(text(await plain.resolve(song, local: [], online: true)) == "آج صبح")
        #expect(text(await picky.resolve(song, local: [], online: false)) == "آج صبح") // Offline: better than nothing.
        t.set("/api/search", .init(error: URLError(.notConnectedToInternet)))
        #expect(text(await picky.resolve(song, local: [], online: true)) == "آج صبح")
        t.set("/api/search", .init(body: "[\(urdu),\(hindi)]"))
        #expect(text(await picky.resolve(song, local: [], online: true)) == "आज सुबह") // The saved Urdu version is replaced.
        let before = t.log.count
        #expect(text(await picky.resolve(song, local: [], online: true)) == "आज सुबह" && t.log.count == before) // And only once.
        await store.update(song.lyricsKey) { $0.found = nil }
        t.set("/api/search", .init(body: "[\(urdu),\(hindi),\(latin),\(record(4, "Another Song", synced: "[00:01.00]wrong"))]"))
        #expect(text(await picky.resolve(song, local: [], online: true)) == "aaj subah")
    }

    @Test func rejectedRecordIsNotOfferedAgain() async {
        let t = FakeTransport(["/api/get": .init(body: record(7)), "/api/search": .init(body: "[\(record(7)),\(record(8, synced: "[00:09.00]other"))]")])
        let (r, store) = make(t)
        _ = await r.resolve(song, local: [], online: true)
        await store.update(song.lyricsKey) { $0.rejected.insert(7); $0.found = nil }
        #expect(await r.resolve(song, local: [], online: true) == .synced(LyricSheet(lines: [.init(time: 9, text: "other")]), .lrclib))
    }

    @Test func rateLimitIsHonouredAndNotCachedAsMissing() async {
        let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_000))
        let t = FakeTransport(["/api/get": .init(status: 429, headers: ["Retry-After": "30"])])
        let (r, _) = make(t) { clock.withLock { $0 } }
        guard case .failed(let until?) = await r.resolve(song, local: [], online: true) else { Issue.record("expected a wait"); return }
        #expect((1_030...1_039.1).contains(until.timeIntervalSince1970))
        t.set("/api/get", .init(body: record(7)))
        _ = await r.resolve(song, local: [], online: true)
        #expect(t.log.count == 1) // Still quiet.
        clock.withLock { $0 = until.addingTimeInterval(1) }
        guard case .synced = await r.resolve(song, local: [], online: true) else { Issue.record("expected lyrics"); return }
    }

    @Test func offlineIsNotMissingButNotFoundIsRememberedForADay() async {
        let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 0))
        let t = FakeTransport(["/api/get": .init(error: URLError(.notConnectedToInternet))])
        let (r, _) = make(t) { clock.withLock { $0 } }
        #expect(await r.resolve(song, local: [], online: true) == .failed(retryAfter: nil))
        t.set("/api/get", .init(status: 404)); t.set("/api/search", .init(body: "[]"))
        #expect(await r.resolve(song, local: [], online: true) == .missing)
        let n = t.log.count
        #expect(await r.resolve(song, local: [], online: true) == .missing)
        #expect(t.log.count == n)
        clock.withLock { $0 += 25 * 3600 }
        _ = await r.resolve(song, local: [], online: true)
        #expect(t.log.count > n)
    }

    @Test func skippedSongIsNeverSent() async {
        let t = FakeTransport(["/api/get": .init(body: record(7))])
        let store = LyricsStore(folder: folder)
        let r = LyricsResolver(store: store, client: LRCLIBClient(transport: t, userAgent: "x"), onlineDelay: .seconds(5))
        let task = Task { await r.resolve(song, local: [], online: true) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        _ = await task.value
        #expect(t.log.isEmpty)
    }

    /// One real request, using the example from LRCLIB's own documentation. Off by default.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LYRICS_LIVE"] == "1")) func realServiceAnswers() async {
        let client = LRCLIBClient(transport: SecureTransport(), userAgent: "LyricCaptions/test")
        let r = LyricsResolver(store: LyricsStore(folder: folder), client: client, onlineDelay: .zero)
        let example = Track(id: "x", title: "I Want to Live", artist: "Borislav Slavov", album: "Baldur's Gate 3 (Original Game Soundtrack)", duration: 233)
        guard case .synced(let sheet, .lrclib) = await r.resolve(example, local: [], online: true) else { Issue.record("no timed lyrics"); return }
        #expect(sheet.lines.count > 5)
        guard case .synced(_, .cache) = await r.resolve(example, local: [], online: true) else { Issue.record("not cached"); return }
    }

    @Test func storeIsPrivateBoundedAndSurvivesDamage() async throws {
        let store = LyricsStore(folder: folder)
        for i in 0..<30 { await store.update("song \(i)") { $0.offset = Double(i) } }
        #expect(await store.load("song 3").offset == 3)
        await store.trim(to: 10)
        #expect(await store.count() == 10)
        for f in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            #expect(!f.lastPathComponent.contains("song"))
            #expect(try FileManager.default.attributesOfItem(atPath: f.path)[.posixPermissions] as? Int == 0o600)
            try Data("{broken".utf8).write(to: f)
        }
        #expect(await store.load("song 29") == SongRecord())
        await store.clear()
        #expect(await store.count() == 0)
    }
}

private func record(_ id: Int, duration2: Double) -> String { record(id, "Paper Lanterns", "Marlo Quill", duration2) }
