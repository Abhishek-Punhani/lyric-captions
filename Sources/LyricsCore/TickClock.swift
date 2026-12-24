import Foundation

/// Estimates the exact position from a player that shows only whole seconds.
///
/// When the display says 12 the song is somewhere between 12 and 13, and the display itself may be
/// late. So every reading is a "not earlier than" limit: the furthest-ahead reading is the best one.
public struct TickClock: Equatable, Sendable {
    /// A display that lags this far behind the estimate means the song really went back or stalled.
    static let clearJump = 2.5, doubt = 1.3, doubtsNeeded = 3
    public private(set) var isPlaying = false
    private var lead = 0.0       // position minus time, while playing
    private var held = 0.0       // position while paused
    private var doubts = 0
    private var started = false

    public init() {}

    public func position(at now: Double) -> Double { isPlaying ? max(0, now + lead) : held }

    public mutating func observe(second: Int, isPlaying playing: Bool, at now: Double) {
        let shown = Double(second), guess = position(at: now)
        defer { isPlaying = playing; started = true }
        guard started, playing == isPlaying else {
            // Starting or stopping: keep the finer estimate when it agrees with the display.
            let exact = started && guess >= shown && guess < shown + 1 ? guess : shown
            held = exact; lead = exact - now; doubts = 0
            return
        }
        guard playing else { if !(guess >= shown && guess < shown + 1) { held = shown }; return }
        if shown > guess { lead = shown - now; doubts = 0; return }
        doubts = guess > shown + Self.doubt ? doubts + 1 : 0
        if guess > shown + Self.clearJump || doubts >= Self.doubtsNeeded { lead = shown - now; doubts = 0 }
    }
}

/// Splits a line into words and guesses when each is sung. Lyrics carry a time per line only, so
/// the words inside a line are an estimate: longer words get more time.
public enum WordTiming {
    public static func words(_ line: String) -> [String] {
        let parts = line.split(separator: " ").map(String.init)
        guard parts.count < 3, line.unicodeScalars.contains(where: Self.isUnspaced) else { return parts }
        // Chinese, Japanese and Thai do not put spaces between words.
        var out: [String] = []
        line.enumerateSubstrings(in: line.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, enclosing, _ in out.append(String(line[enclosing])) }
        return out.isEmpty ? parts : out
    }

    public static func isUnspaced(_ u: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(u.value) || (0x3400...0x9FFF).contains(u.value) || (0x0E00...0x0E7F).contains(u.value)
    }

    /// Start of each word in seconds after the line starts, for a line on screen for `duration`.
    public static func starts(_ words: [String], duration: Double) -> [Double] {
        guard !words.isEmpty else { return [] }
        let weights = words.map { Double($0.count) + 2 }
        let sung = min(max(duration, 0) * 0.92, Double(words.count) * 0.45 + 0.2)
        let total = weights.reduce(0, +)
        var sum = 0.0
        return weights.map { w in defer { sum += w }; return sum / total * sung }
    }
}
