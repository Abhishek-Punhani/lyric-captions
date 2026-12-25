import AppKit
import LyricsCore
import Foundation
import Testing
@testable import CaptionsKit

private func json(_ s: String) -> Data { Data(s.utf8) }
private func state(_ title: String, _ second: Int, playing: Bool = true, duration: Double = 60) -> PlayerState {
    PlayerState(json: json(#"{"type":"state","title":"\#(title)","artist":"Band","duration":\#(duration),"second":\#(second),"playing":\#(playing)}"#))!
}

@Suite struct MessageTests {
    @Test func badMessagesAreRefused() {
        for s in ["", "{}", "[]", #"{"type":"state","second":3}"#, #"{"type":"state","title":"A","second":-1}"#, #"{"type":"state","title":"A","second":1e9}"#,
                  #"{"type":"other","title":"A","second":1}"#, #"{"type":"state","title":"\#(String(repeating: "x", count: 5000))","second":1}"#] {
            #expect(PlayerState(json: json(s)) == nil)
        }
    }
    @Test func textIsCleanedAndAgeBounded() {
        let s = PlayerState(json: json(#"{"type":"state","title":"A\u202Eb\u0007","artist":"B","second":4,"playing":true,"at":0}"#))!
        #expect(s.title == "Ab" && s.age == 2)
        #expect(PlayerState(json: json(#"{"type":"state","title":"A","second":4,"at":99999999999999}"#))!.age == 0)
    }
    @Test func onlyOurExtensionMayConnect() {
        #expect(PlayerLink.accepts([("Host", "127.0.0.1"), ("Origin", PlayerLink.origin)]))
        for bad in [[], [("Origin", "https://example.com")], [("Origin", PlayerLink.origin + ".example.com")], [("origin", PlayerLink.origin), ("Origin", "https://example.com")]] as [[(name: String, value: String)]] {
            #expect(!PlayerLink.accepts(bad))
        }
    }
    @Test func extensionKeyMatchesTheAllowedOrigin() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let m = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("extension/manifest.json"))) as! [String: Any]
        #expect(PlayerLink.extensionID(publicKey: m["key"] as! String).map { "chrome-extension://" + $0 } == PlayerLink.origin)
    }
}

@MainActor @Suite(.serialized) struct LinkTests {
    func connect(_ port: UInt16, _ origin: String?) async -> Bool {
        var r = URLRequest(url: URL(string: "ws://127.0.0.1:\(port)/")!)
        if let origin { r.setValue(origin, forHTTPHeaderField: "Origin") }
        let t = URLSession.shared.webSocketTask(with: r)
        t.resume()
        defer { t.cancel(with: .goingAway, reason: nil) }
        // A refused client may never hear back, so give up after a second.
        Task { try? await Task.sleep(for: .seconds(1)); t.cancel() }
        do { try await t.send(.string(#"{"type":"state","title":"Paper","artist":"B","second":7,"playing":true}"#)); try await Task.sleep(for: .milliseconds(200)); return true } catch { return false }
    }
    @Test func realSocketChecksTheOrigin() async throws {
        let link = PlayerLink(); var got: [PlayerState?] = []
        link.onState = { got.append($0) }
        link.start(port: 47931); defer { link.stop() }
        try await Task.sleep(for: .milliseconds(300))
        _ = await connect(47931, "https://example.com"); _ = await connect(47931, nil)
        #expect(got.isEmpty && !link.isConnected)
        #expect(await connect(47931, PlayerLink.origin))
        #expect(got.first??.title == "Paper" && got.first??.second == 7)
        try await Task.sleep(for: .milliseconds(300))
        #expect(got.last == .some(nil) && !link.isConnected) // Closing the browser clears the captions.
        // A stranger must not push out the real extension.
        var r = URLRequest(url: URL(string: "ws://127.0.0.1:47931/")!); r.setValue(PlayerLink.origin, forHTTPHeaderField: "Origin")
        let real = URLSession.shared.webSocketTask(with: r); real.resume(); defer { real.cancel() }
        try await real.send(.string(#"{"type":"hello"}"#)); try await Task.sleep(for: .milliseconds(200)); #expect(link.isConnected)
        let before = got.count
        _ = await connect(47931, "https://example.com")
        #expect(link.isConnected && got.count == before)
        link.press(.next)
        if case .string(let m) = try await real.receive() { #expect(m == #"{"press":"next"}"#) } else { Issue.record("no text message") }
    }
}

@MainActor @Suite struct EngineTests {
    @Test func linesWordsPauseAndSongChange() async throws {
        var t = 100.0, captions: [Caption?] = [], word = -1
        let e = CaptionEngine(now: { t }) { track in
            track.title == "None" ? .missing : .synced(LyricSheet(lines: [.init(time: 2, text: "one two three"), .init(time: 6, text: ""), .init(time: 8, text: "last \(track.title)")]), .file)
        }
        e.onCaption = { captions.append($0) }; e.onWord = { word = $0 }
        func at(_ s: Int, _ title: String = "A", playing: Bool = true) async throws { e.apply(state(title, s, playing: playing)); try await Task.sleep(for: .milliseconds(30)); e.apply(state(title, s, playing: playing)) }
        try await at(0); #expect(captions.isEmpty)
        t += 2; try await at(2); #expect(captions.last??.words == ["one", "two", "three"] && word == 0)
        t += 1; try await at(3); #expect(word >= 1)
        try await at(3, playing: false); let held = word; t += 50; try await at(3, playing: false); #expect(word == held && captions.last??.id == 0)
        try await at(6); #expect(captions.last == .some(nil)) // An empty line clears the caption.
        t += 2; try await at(8); #expect(captions.last??.words == ["last", "A"])
        try await at(0, "None"); #expect(captions.last == .some(nil) && e.status == .ready(.missing))
        e.apply(nil); #expect(e.status == .noPlayer)
    }
    @Test func lateAnswerForTheOldSongIsDropped() async throws {
        let e = CaptionEngine { t in
            if t.title == "Slow" { try? await Task.sleep(for: .milliseconds(150)) }
            return .synced(LyricSheet(lines: [.init(time: 0, text: t.title)]), .file)
        }
        var last: Caption?; e.onCaption = { last = $0 }
        e.apply(state("Slow", 1)); try await Task.sleep(for: .milliseconds(20)); e.apply(state("Quick", 1))
        try await Task.sleep(for: .milliseconds(300)); #expect(last?.words == ["Quick"])
    }
    @Test func ownFileCannotEscapeItsFolder() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), inner = base.appendingPathComponent("in")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: base) }
        try "[00:01.00] secret".write(to: base.appendingPathComponent("x.lrc"), atomically: true, encoding: .utf8)
        try "[00:01.00] mine".write(to: inner.appendingPathComponent("B - A.lrc"), atomically: true, encoding: .utf8)
        #expect(CaptionsApp.own(Track(id: "", title: "A", artist: "B"), in: inner).count == 1)
        #expect(CaptionsApp.own(Track(id: "", title: "x", artist: "../"), in: inner).isEmpty)
    }
}

@MainActor @Suite(.serialized) struct WindowTests {
    func make() -> (CaptionSettings, CaptionWindow) {
        _ = NSApplication.shared
        let s = CaptionSettings(UserDefaults(suiteName: "test-\(UUID().uuidString)")!), w = CaptionWindow(settings: s)
        s.onChange = { w.rebuild() }
        return (s, w)
    }
    @Test func longLinesStayOnOneRow() {
        for text in ["short", String(repeating: "wonderful ", count: 40), "紙の船が池に浮かぶ", "שלום עולם טוב"] {
            for motion in CaptionMotion.allCases {
                var st = CaptionStyle(); st.motion = motion; st.size = 80
                let l = LineView(Caption(id: 0, words: WordTiming.words(text)), style: st, maxWidth: 1200, calm: true)
                #expect(l.frame.width <= 1240)
                #expect(Set(l.words.map { $0.frame.minY }).count == 1)
                for page in l.pages {
                    let xs = l.words[page].map { $0.frame.midX }
                    #expect(text.hasPrefix("ש") ? xs == xs.sorted(by: >) : xs == xs.sorted())
                    l.sing(page.upperBound - 1)
                    #expect(l.words.indices.allSatisfy { (l.words[$0].alphaValue > 0) == page.contains($0) })
                }
                #expect(l.pages.count == (text.count > 200 ? l.pages.count : 1) && l.pages.reduce(0) { $0 + $1.count } == l.words.count)
            }
        }
    }
    @Test func windowIsClearClickThroughAndOverFullScreen() {
        let (_, w) = make()
        #expect(!w.panel.isOpaque && w.panel.backgroundColor == .clear && !w.panel.hasShadow && w.panel.ignoresMouseEvents)
        #expect(w.panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]) && w.panel.level > .floating && !w.panel.canBecomeKey)
        w.isMoving = true; #expect(!w.panel.ignoresMouseEvents); w.isMoving = false; #expect(w.panel.ignoresMouseEvents)
    }
    @Test func positionAndLookChangeAtOnce() throws {
        let (s, w) = make(); let screen = try #require(w.screen)
        w.isPlaying = true; w.show(Caption(id: 0, words: ["hello", "there"]))
        let low = w.panel.frame.midY; #expect(low < screen.frame.minY + screen.frame.height * 0.2)
        s.style.y = 0.9; #expect(w.panel.frame.midY > screen.frame.minY + screen.frame.height * 0.8)
        let small = w.strip.line!.frame.height; s.style.size = 90; #expect(w.strip.line!.frame.height > small * 1.5)
        s.captionsOn = false; #expect(w.strip.line == nil); w.panel.orderOut(nil)
    }
    @Test func hoverShowsButtonsThenHidesThem() async throws {
        let (_, w) = make()
        w.isPlaying = true; w.show(Caption(id: 0, words: ["hello"]))
        try await Task.sleep(for: .milliseconds(300))
        w.pointerMoved(NSPoint(x: w.panel.frame.minX + 2, y: w.panel.frame.minY + 2)); #expect(w.buttonsPanel == nil)
        let f = w.panel.convertToScreen(w.strip.line!.frame); w.pointerMoved(NSPoint(x: f.midX, y: f.midY))
        let b = try #require(w.buttonsPanel); #expect(b.isVisible && !b.frame.intersects(f))
        w.pointerMoved(NSPoint(x: 5, y: 900)); try await Task.sleep(for: .milliseconds(800)); #expect(!b.isVisible); w.panel.orderOut(nil)
    }
    @Test func damagedSettingsAreRepaired() {
        var s = CaptionStyle(); s.size = .infinity; s.y = -4; s.outlineWidth = 900
        #expect(s.checked.size == 40 && s.checked.y == 0.02 && s.checked.outlineWidth == 10)
        #expect(NSColor(hex: "#FFD84D").hex == "#FFD84D")
    }
}
