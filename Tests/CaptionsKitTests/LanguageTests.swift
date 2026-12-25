import AppKit
import LyricsCore
import Foundation
import KeyShortcuts
import os
import Testing
@testable import CaptionsKit

private let hindi = ["आज सुबह मैं बाज़ार गया", "और दो किलो आम लाया", "", "फिर चाय पीकर घर आया"]
private let typed = ["aaj subah main bazaar gaya tha", "aur do kilo aam laya main", "hello my friend, how are you today", "phir chai peekar ghar aaya main"]

@MainActor @Suite struct TranslatorTests {
    func finish(_ t: Translator, _ seconds: Double = 5) async throws {
        let end = Date().addingTimeInterval(seconds)
        while t.state == .working, Date() < end { try await Task.sleep(for: .milliseconds(20)) }
    }
    @Test func picksTheRightTool() {
        #expect(Translator.route(hindi) == .apple("hi"))
        #expect(Translator.route(typed) == .model)
        #expect(Translator.route(["Paper boats go down the river", "and nobody knows where they went"]) == .none)
        #expect(Translator.route(["Hoy compré tres naranjas en el mercado", "y después volví a mi casa"]) == .apple("es"))
        #expect(Translator.route([]) == .none && Translator.route(["", "12"]) == .none)
        #expect(!Translator.needsWork("hello my friend, how are you today", in: .model) && !Translator.needsWork("♪", in: .model))
    }
    @Test func refusesChatter() {
        #expect(Translator.isSane("I went to the market", for: "main bazaar gaya"))
        for bad in ["", "I'm sorry, I can't help", "one\ntwo", String(repeating: "word ", count: 60), "आज सुबह"] { #expect(!Translator.isSane(bad, for: "main bazaar gaya")) }
    }
    @Test func linesOnScreenComeFirstRepeatsOnceAndSongsDoNotMix() async throws {
        let asked = OSAllocatedUnfairLock(initialState: [String]())
        let t = Translator(batch: { _, _ in [:] }, single: { line in
            asked.withLock { $0.append(line) }
            try? await Task.sleep(for: .milliseconds(30)); return "English \(line.count)"
        })
        var ready: [Int] = []; t.onLine = { ready.append($0) }
        let song = (0..<6).map { "main gaya tha number \(String(repeating: "x", count: $0))" } + ["main gaya tha number "]
        t.load(song); t.look(at: 4)
        try await finish(t)
        #expect(asked.withLock { $0.first } == song[4] && Set(asked.withLock { $0 }).count == asked.withLock { $0.count })
        #expect(t.state == .ready && Set(ready) == Set(0..<7) && t.text(0) == t.text(6) && t.text(99) == nil)
        t.load(typed); try await Task.sleep(for: .milliseconds(10)); t.load(["Paper boats go down the river"])
        #expect(t.state == .notNeeded); let n = asked.withLock { $0.count }
        try await Task.sleep(for: .milliseconds(120)); #expect(asked.withLock { $0.count } <= n + 1 && t.text(0) == nil)
        t.load([]); #expect(t.state == .idle)
    }
    @Test func aMissingToolIsReported() async throws {
        let t = Translator(batch: { _, _ in [:] }, single: { _ in throw TranslatorProblem(text: "no tool") })
        t.load(typed); try await finish(t); #expect(t.state == .unavailable("no tool"))
    }
    /// The real tools of this Mac. Skipped where they are not installed.
    @Test func thisMacTranslates() async throws {
        for song in [hindi, typed] {
            let t = Translator(); let start = Date()
            t.load(song); try await finish(t, 40)
            if case .unavailable = t.state { continue }
            print("REAL", String(format: "%.1fs", Date().timeIntervalSince(start)), song.indices.map { t.text($0) ?? "-" })
            #expect(t.state == .ready && t.text(0)?.lowercased().contains("market") == true)
        }
    }
}

@MainActor @Suite(.serialized) struct LanguageWindowTests {
    @Test func translationSitsUnderTheLineAndOnScreen() throws {
        _ = NSApplication.shared
        let s = CaptionSettings(UserDefaults(suiteName: "test-\(UUID().uuidString)")!), w = CaptionWindow(settings: s)
        s.onChange = { w.rebuild() }
        w.isPlaying = true; w.hasMeanings = true
        for (size, y) in [(40.0, 0.1), (110, 0.02), (40, 0.98)] {
            s.style.size = size; s.style.y = y
            w.show(Caption(id: 1, words: ["aaj", "subah"])); let before = w.strip.line!.frame
            w.explain("this morning")
            let line = w.strip.line!.frame, sub = try #require(w.strip.sub?.frame)
            #expect(line == before) // The lyric does not jump.
            #expect(sub.maxY <= line.minY + 7 && sub.minY >= 0 && w.panel.frame.minY + sub.minY >= w.screen!.frame.minY)
        }
        // Changing the layout must not leave a ghost of the old line behind.
        w.hasMeanings = false; #expect(w.strip.subviews.count == 3 && w.strip.sub == nil); w.hasMeanings = true
        w.explain(String(repeating: "endless ", count: 200)); #expect(w.strip.sub!.pages.count == 1 && w.strip.sub!.frame.width <= w.panel.frame.width)
        w.show(Caption(id: 2, words: ["next"])); #expect(w.strip.sub == nil) // Never the old meaning under a new line.
        w.panel.orderOut(nil)
    }
    @Test func updatingKeepsTheUsersLook() throws {
        let d = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        d.set(Data(##"{"font":"","size":77,"bold":false,"capitals":true,"text":"#112233","highlight":"#445566","outline":"#000000","outlineWidth":2,"shadow":true,"box":0,"motion":"pop","x":0.3,"y":0.4,"display":"","lead":0.5}"##.utf8), forKey: "style")
        let s = CaptionSettings(d)
        #expect(s.style.size == 77 && s.style.motion == .pop && s.style.x == 0.3 && s.style.subSize == 0.6)
        #expect(CaptionStyle.load(Data("junk".utf8)) == CaptionStyle())
        s.keys[.next] = KeyCombo(keyCode: 40, modifiers: 4096)
        #expect(CaptionSettings(d).keys[.next]?.keyCode == 40 && CaptionSettings(d).keys[.previous] == KeyAction.previous.standard)
        #expect(Set(KeyAction.allCases.map(\.standard.label)).count == KeyAction.allCases.count)
    }
    @Test func lettersChangeWhileTheSongPlays() async throws {
        let e = CaptionEngine { _ in .synced(LyricSheet(lines: [.init(time: 0, text: "होना था प्यार")]), .file) }
        var last: Caption?, lines: [String] = []; e.onCaption = { last = $0 }; e.onLines = { lines = $0 }
        e.spell = Romanizer.line
        e.apply(PlayerState(json: Data(#"{"type":"state","title":"A","artist":"B","duration":60,"second":1,"playing":true}"#.utf8))!)
        try await Task.sleep(for: .milliseconds(100))
        #expect(last?.words == ["hona", "tha", "pyaar"] && lines == ["होना था प्यार"])
        e.spell = { $0 }; #expect(last?.words == ["होना", "था", "प्यार"])
    }
}
