import Testing
@testable import LyricsCore

@Suite struct TickClockTests {
    /// Feeds a player that shows whole seconds, with the display late by `lag`.
    func run(from start: Double, to end: Double, lag: (Int) -> Double) -> [Double] {
        var c = TickClock(), errors: [Double] = []
        c.observe(second: Int(start), isPlaying: true, at: 100)
        for n in (Int(start) + 1)...Int(end) {
            let t = 100 + Double(n) - start + lag(n)
            c.observe(second: n, isPlaying: true, at: t)
            errors.append(c.position(at: t) - (start + t - 100))
        }
        return errors
    }
    @Test func exactAfterFirstTick() { #expect(run(from: 3.7, to: 40) { _ in 0 }.allSatisfy { abs($0) < 0.001 }) }
    @Test func lateDisplayDoesNotPullTheClockBack() {
        let e = run(from: 0.2, to: 60) { $0 % 4 == 0 ? 0.02 : 0.9 }
        #expect(e.dropFirst(4).allSatisfy { abs($0) < 0.03 })
    }
    @Test func seeksBothWays() {
        var c = TickClock()
        c.observe(second: 50, isPlaying: true, at: 0)
        c.observe(second: 90, isPlaying: true, at: 1); #expect(c.position(at: 1) == 90)
        c.observe(second: 10, isPlaying: true, at: 2); #expect(c.position(at: 2) == 10)
    }
    @Test func smallStepBackIsAcceptedAfterThreeReadings() {
        var c = TickClock()
        c.observe(second: 50, isPlaying: true, at: 0)
        for i in 1...3 { c.observe(second: 48 + i, isPlaying: true, at: Double(i)) }
        #expect(abs(c.position(at: 3) - 51) < 0.001)
    }
    @Test func pauseKeepsTheFraction() {
        var c = TickClock()
        c.observe(second: 5, isPlaying: true, at: 0)
        c.observe(second: 5, isPlaying: false, at: 0.6)
        #expect(abs(c.position(at: 99) - 5.6) < 0.001)
        c.observe(second: 5, isPlaying: true, at: 100)
        #expect(abs(c.position(at: 100.2) - 5.8) < 0.001)
    }
}

@Suite struct WordTimingTests {
    @Test func ordered() {
        let s = WordTiming.starts(["a", "considerably", "short", "line"], duration: 5)
        #expect(s.first == 0 && s == s.sorted() && s.last! < 5)
        #expect(s[2] - s[1] > s[1] - s[0])
    }
    @Test func fitsAVeryShortLine() { #expect(WordTiming.starts(["one", "two", "three"], duration: 0.3).allSatisfy { $0 < 0.3 }) }
    @Test func edges() {
        #expect(WordTiming.starts([], duration: 3).isEmpty)
        #expect(WordTiming.words("two  words") == ["two", "words"])
        #expect(WordTiming.words("紙の船が浮かぶ").count > 1)
        #expect(WordTiming.words("紙の船が浮かぶ").joined() == "紙の船が浮かぶ")
    }
}
