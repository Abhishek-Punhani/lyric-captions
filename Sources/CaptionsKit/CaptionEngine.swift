import LyricsCore
import Foundation

struct Caption: Equatable { var id: Int; var words: [String] }

/// Turns player readings into the line and the word to show. One timer is set for the next change,
/// so nothing runs while the music is paused.
@MainActor
final class CaptionEngine {
    enum Status: Equatable { case noPlayer, searching, ready(LyricsResult) }

    var onCaption: ((Caption?) -> Void)?
    /// Index of the word being sung.
    var onWord: ((Int) -> Void)?
    var onStatus: (() -> Void)?
    /// The song's lines as written, before any change of letters. Empty when there are none.
    var onLines: (([String]) -> Void)?
    /// Changes how a line is written on screen.
    var spell: (String) -> String = { $0 } { didSet { respell() } }

    private(set) var track: Track?
    private(set) var status = Status.noPlayer { didSet { if status != oldValue { onStatus?() } } }
    private(set) var isPlaying = false { didSet { if isPlaying != oldValue { onStatus?() } } }
    /// Seconds. Positive shows lines earlier.
    var lead = 0.0 { didSet { if lead != oldValue { refresh() } } }

    private let resolve: @MainActor (Track) async -> LyricsResult
    private let now: () -> Double
    private var clock = TickClock()
    private var cursor = LyricCursor()
    private var lookup: Task<Void, Never>?
    private var timer: Timer?
    private var retry: Timer?
    private var written: [[String]] = []
    private var shown: Caption?
    private var shownWord = -1

    init(now: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }, resolve: @escaping @MainActor (Track) async -> LyricsResult) {
        self.now = now
        self.resolve = resolve
    }

    var position: Double { clock.position(at: now()) }

    func apply(_ s: PlayerState?) {
        guard let s else {
            lookup?.cancel(); retry?.invalidate()
            track = nil; clock = TickClock(); isPlaying = false; status = .noPlayer; onLines?([])
            return refresh()
        }
        // The page can show the new title a moment before the new length, so length alone is not a new song.
        if track?.title != s.title || track?.artist != s.artist {
            track = Track(id: "", title: s.title, artist: s.artist, duration: s.duration)
            clock = TickClock()
            search()
        } else if let old = track?.duration, abs(old - s.duration) > 1.5 {
            track?.duration = s.duration
            if case .ready(.synced) = status {} else { search() }
        }
        clock.observe(second: s.second, isPlaying: s.playing, at: now() - s.age)
        isPlaying = s.playing
        refresh()
    }

    func search() {
        guard let wanted = track else { return }
        lookup?.cancel(); retry?.invalidate()
        cursor = LyricCursor()
        status = .searching
        onLines?([])
        lookup = Task { [weak self, resolve] in
            let result = await resolve(wanted)
            // A slow answer for the previous song must never appear over the next one.
            guard let self, !Task.isCancelled, self.track == wanted else { return }
            self.cursor = LyricCursor()
            self.status = .ready(result)
            if case .synced(let sheet, _) = result { self.onLines?(sheet.lines.map(\.text)) }
            self.respell()
            if case .failed(let until) = result { self.retryLater(max(until?.timeIntervalSinceNow ?? 0, 60)) }
        }
    }

    private func respell() {
        guard case .ready(.synced(let sheet, _)) = status else { written = []; return refresh() }
        written = sheet.lines.map { WordTiming.words(spell($0.text)) }
        refresh()
    }

    private func retryLater(_ delay: Double) {
        retry = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.search() } }
    }

    private func refresh() {
        timer?.invalidate(); timer = nil
        guard case .ready(.synced(let sheet, _)) = status else { return show(nil, -1) }
        let t = position + lead
        var nextEvent = sheet.nextChange(after: t)
        if let i = cursor.advance(to: t, in: sheet), written.indices.contains(i), !written[i].isEmpty {
            let words = written[i], start = sheet.lines[i].time
            let end = i + 1 < sheet.lines.count ? sheet.lines[i + 1].time : start + 8
            let starts = WordTiming.starts(words, duration: end - start)
            let word = (starts.lastIndex { start + $0 <= t }) ?? 0
            // The last line does not stay for the rest of the song.
            if i + 1 == sheet.lines.count, t > end { show(nil, -1) } else {
                show(Caption(id: i, words: words), word)
                if word + 1 < starts.count { nextEvent = min(nextEvent ?? .infinity, start + starts[word + 1]) }
                else if i + 1 == sheet.lines.count { nextEvent = end }
            }
        } else { show(nil, -1) }
        guard isPlaying, let nextEvent else { return }
        let timer = Timer(timeInterval: max(0.005, nextEvent - t + 0.002), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func show(_ c: Caption?, _ word: Int) {
        if c != shown { shown = c; shownWord = -1; onCaption?(c) }
        if word != shownWord { shownWord = word; if c != nil { onWord?(word) } }
    }
}
