import AppKit
import Foundation
import Testing
@testable import CaptionsKit

@MainActor @Suite(.serialized) struct IslandTests {
    private func make() -> (CaptionSettings, CaptionWindow) {
        _ = NSApplication.shared
        let s = CaptionSettings(UserDefaults(suiteName: "test-\(UUID().uuidString)")!), w = CaptionWindow(settings: s)
        s.onChange = { w.rebuild() }
        w.notch = { _ in Notch(width: 200, height: 38) }
        return (s, w)
    }
    private let song = Song(title: "Paper Boats", artist: "Band", duration: 215)

    @Test func timeIsWrittenLikeAPlayerWritesIt() {
        #expect(IslandView.clockText(83.9, of: 215) == "1:23 / 3:35")
        #expect(IslandView.clockText(400, of: 215) == "3:35 / 3:35" && IslandView.clockText(-2, of: 0) == "0:00")
        #expect(IslandView.clockText(3725, of: 7200) == "1:02:05")
    }

    @Test func itHangsFromTheTopInTheMiddleAndKeepsTheNotchFree() throws {
        let (s, w) = make(); defer { w.panel.orderOut(nil) }; let screen = try #require(w.screen)
        w.isPlaying = true; w.song = song; w.second = { 83 }; w.hasMeanings = true; s.style.island = true
        for size in [11.0, 15, 28] {
            for words in [["short"], String(repeating: "wonderful ", count: 30).split(separator: " ").map(String.init)] {
                s.style.islandSize = size; w.show(Caption(id: 1, words: words)); w.explain("the meaning of it"); w.rebuild(); w.explain("the meaning of it")
                let i = w.strip.island, on = w.panel.convertToScreen(try #require(w.strip.area))
                #expect(on.maxY == screen.frame.maxY && abs(on.midX - screen.frame.midX) <= 1 && on.width >= 392)
                #expect(w.strip.line == nil && w.strip.backdrop.alphaValue == 0)
                for v in [i.line!, i.sub ?? i.line!, i.title] { // Nothing sits behind the camera or outside the shape.
                    #expect(v.frame.minY >= IslandView.above + 38 && v.frame.maxY <= i.bounds.height + 1 && v.frame.minX >= 0 && v.frame.maxX <= i.bounds.width, "\(size) \(v.frame) \(i.bounds)")
                }
                #expect(i.bars.frame.maxX < i.bounds.midX - 100 && i.time.frame.minX > i.bounds.midX + 100)
            }
        }
    }

    @Test func itShowsTheSongWithoutLyricsAndLeavesWithIt() {
        let (s, w) = make(); defer { w.panel.orderOut(nil) }
        s.style.island = true; w.show(nil); #expect(w.strip.island.isHidden)
        w.isPlaying = true; w.second = { 5 }; w.song = song
        #expect(!w.strip.island.isHidden && w.strip.island.title.stringValue == "Paper Boats · Band" && w.strip.island.time.stringValue == "0:05 / 3:35")
        let low = w.strip.island.frame.height; w.show(Caption(id: 0, words: ["hello"])); w.rebuild(); #expect(w.strip.island.frame.height > low)
        s.captionsOn = false; #expect(w.strip.island.isHidden); s.captionsOn = true; #expect(!w.strip.island.isHidden)
        w.song = nil; #expect(w.strip.island.isHidden)
    }

    @Test func barsAndTimeStandStillWhilePausedAndTheIslandGoesAway() {
        let (s, w) = make(); var time = 10.0; w.now = { time }; defer { w.panel.orderOut(nil) }
        s.style.island = true; w.isPlaying = true; w.song = song
        #expect(w.strip.island.bars.isMoving != NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        w.isPlaying = false; #expect(!w.strip.island.bars.isMoving && w.opacity == 1)
        time += 11; w.rebuild(); #expect(w.opacity == 0)
        w.isPlaying = true; #expect(w.opacity == 1)
    }

    @Test func switchingBackBringsTheFloatingLineBack() {
        let (s, w) = make(); defer { w.panel.orderOut(nil) }
        w.isPlaying = true; w.song = song; w.show(Caption(id: 0, words: ["hello"]))
        s.style.island = true; #expect(w.strip.line == nil && w.strip.island.line != nil)
        s.style.island = false; #expect(w.strip.line != nil && w.strip.island.isHidden)
    }
}
