import AppKit
import Foundation
import Testing
@testable import CaptionsKit

@MainActor @Suite struct PausedTests {
    private func window() -> CaptionWindow {
        _ = NSApplication.shared
        return CaptionWindow(settings: CaptionSettings(UserDefaults(suiteName: "test-\(UUID().uuidString)")!))
    }
    private let line = Caption(id: 0, words: ["Paper", "boats"])

    /// Chrome sometimes drops its link for a moment. The lyrics then load again and the line is redrawn.
    @Test func aHiddenPausedLineStaysHiddenWhenItIsRedrawn() {
        let w = window(); var time = 100.0; w.now = { time }
        w.isPlaying = true; w.show(line)
        #expect(w.opacity == 1)
        w.isPlaying = false
        #expect(w.opacity == 0.45)
        time += 11
        w.show(nil); w.show(line); #expect(w.opacity == 0)
        w.hasMeanings = true; #expect(w.opacity == 0)
        w.hasMeanings = false; #expect(w.opacity == 0)
        w.isPlaying = true
        #expect(w.opacity == 1)
    }

    @Test func aRedrawDoesNotRestartTheCountdown() {
        let w = window(); var time = 100.0; w.now = { time }
        w.isPlaying = true; w.show(line); w.isPlaying = false
        time += 6; w.rebuild(); #expect(w.opacity == 0.45)
        time += 6; w.rebuild(); #expect(w.opacity == 0)
    }

    @Test func aSongThatWasAlreadyPausedShowsNothing() {
        let w = window(); w.show(line)
        #expect(w.opacity == 0)
    }

    @Test func settingsStillShowTheLineWhilePaused() {
        let w = window(); w.show(line)
        w.isPreviewing = true; #expect(w.opacity == 1)
        w.isPreviewing = false; #expect(w.opacity == 0)
        w.isMoving = true; #expect(w.opacity == 1)
    }

    @Test func buttonsStayUnderThePointerWhileTheNextSongLoads() async throws {
        let w = window(); w.isPlaying = true; w.show(line); defer { w.panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(300))
        let f = w.panel.convertToScreen(w.strip.line!.frame); w.pointerMoved(NSPoint(x: f.midX, y: f.midY))
        let b = try #require(w.buttonsPanel), on = NSPoint(x: b.frame.midX, y: b.frame.midY)
        w.pointer = { on }; w.pointerMoved(on); w.show(nil); #expect(b.isVisible)
        w.pointer = { .zero }; w.pointerMoved(.zero)
        for _ in 0..<100 where b.isVisible { try await Task.sleep(for: .milliseconds(100)) } // A busy computer runs timers late.
        #expect(!b.isVisible)
    }
}
