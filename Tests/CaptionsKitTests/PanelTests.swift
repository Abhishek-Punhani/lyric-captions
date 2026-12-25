import AppKit
import Foundation
import SwiftUI
import Testing
@testable import CaptionsKit

@MainActor @Suite(.serialized) struct PanelTests {
    /// Red says how far right a pixel was in the picture, green how far down.
    private func picture(_ w: Int, _ h: Int) -> CGImage {
        var d = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let i = (y * w + x) * 4; d[i] = UInt8(x * 255 / max(1, w - 1)); d[i + 1] = UInt8(y * 255 / max(1, h - 1)); d[i + 2] = 40; d[i + 3] = 255 } }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(d) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
    /// [red, green, blue, alpha] of a pixel, counted from the top left.
    private func paint(_ w: Int, _ h: Int, _ s: CaptionStyle, _ p: CGImage?) -> (Int, Int) -> [Int] {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        BackdropView.paint(c, CGRect(x: 0, y: 0, width: w, height: h), s, picture: p)
        let b = c.data!.bindMemory(to: UInt8.self, capacity: w * h * 4), all = Array(UnsafeBufferPointer(start: b, count: w * h * 4))
        return { x, y in (0..<4).map { Int(all[(y * w + x) * 4 + $0]) } }
    }

    @Test func cropKeepsTheShapeAndStaysInside() {
        let box = CGSize(width: 600, height: 100)
        for image in [CGSize(width: 4000, height: 3000), CGSize(width: 300, height: 2000), CGSize(width: 9000, height: 200), CGSize(width: 40, height: 40), box] {
            for f in [0, 0.3, 1.0] {
                let r = PanelMath.crop(image: image, box: box, x: f, y: f)
                #expect(abs(r.width / r.height - 6) < 0.0001)
                #expect(r.minX >= 0 && r.minY >= 0 && r.maxX <= image.width + 0.001 && r.maxY <= image.height + 0.001)
                #expect(abs(r.width - image.width) < 0.001 || abs(r.height - image.height) < 0.001) // As much as possible is kept.
            }
        }
        #expect(PanelMath.crop(image: CGSize(width: 600, height: 300), box: box, x: 0.5, y: 0.5) == CGRect(x: 0, y: 100, width: 600, height: 100))
        #expect(PanelMath.crop(image: .zero, box: box, x: 0, y: 0) == .zero)
    }

    @Test func borderIsExactlyAsWideAsAsked() {
        for b in [1, 2, 5, 13] {
            var s = CaptionStyle(); s.border = Double(b); s.borderColor = "#FF0000"; s.box = 1; s.boxColor = "#0000FF"; s.corner = 12
            let at = paint(200, 80, s, nil)
            for i in 0..<b { for p in [at(i, 40), at(199 - i, 40), at(100, i), at(100, 79 - i)] { #expect(p == [255, 0, 0, 255]) } }
            for p in [at(b, 40), at(199 - b, 40), at(100, b), at(100, 79 - b)] { #expect(p == [0, 0, 255, 255]) } // Not one pixel more.
            #expect(at(0, 0)[3] == 0) // Outside the round corner.
        }
    }

    @Test func pictureFillsUpToTheBorderAndIsCutInTheRightPlace() {
        var s = CaptionStyle(); s.image = "x.png"; s.border = 4; s.borderColor = "#0000FF"; s.corner = 0
        // The inside is 200 x 50. The picture is 400 x 400, so half size, and a quarter of its height shows.
        for (y, first, last) in [(0.0, 0, 63), (0.5, 96, 159), (1.0, 191, 255)] {
            s.imageY = y
            let at = paint(208, 58, s, picture(400, 400))
            #expect(at(3, 29) == [0, 0, 255, 255] && at(204, 29) == [0, 0, 255, 255])
            #expect(at(4, 29)[0] <= 2 && at(203, 29)[0] >= 253) // Both sides reach the border, nothing lost under it.
            #expect(abs(at(100, 4)[1] - first) <= 2 && abs(at(100, 53)[1] - last) <= 2)
            #expect(at(4, 4)[3] == 255 && at(203, 53)[3] == 255)
        }
        // A wide picture is cut left and right instead.
        for (x, first) in [(0.0, 0), (1.0, 128)] { s.imageX = x; let at = paint(208, 58, s, picture(400, 50)); #expect(abs(at(4, 29)[0] - first) <= 2) }
        // A small one grows to fill.
        let at = paint(208, 58, s, picture(20, 20)); #expect(at(4, 4)[3] == 255 && at(203, 53)[3] == 255)
        s.imageOpacity = 0.5; #expect(abs(paint(208, 58, s, picture(20, 20))(100, 29)[3] - 128) <= 2)
    }

    @Test func nothingIsDrawnUnlessAskedFor() {
        let s = CaptionStyle(); #expect(!s.hasPanel && paint(60, 30, s, nil)(30, 15)[3] == 0)
        var b = s; b.border = 3; #expect(b.hasPanel && paint(60, 30, b, nil)(30, 15)[3] == 0 && paint(60, 30, b, nil)(1, 15)[3] == 255)
    }

    @Test func damagedSettingsAreSafeAndOldOnesStillWork() {
        var s = CaptionStyle(); s.border = 1e9; s.corner = -.infinity; s.image = "../../secret"; s.imageX = .nan; s.panelWidth = 0.01
        let c = s.checked; #expect(c.border == 20 && c.corner == 10 && c.image.isEmpty && c.imageX == 0.5 && c.panelWidth == 0.2)
        let old = CaptionStyle.load(Data(#"{"box":0.4,"size":50}"#.utf8)); #expect(old.box == 0.4 && old.size == 50 && old.boxColor == "#000000" && old.border == 0)
    }

    private func made() throws -> (Extras, URL) {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("extras-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return (Extras(u.appendingPathComponent("app")), u)
    }
    private func save(_ i: CGImage, _ u: URL) throws { try NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: u) }

    @Test func picturesAreCopiedMadeSmallerAndCleanedUp() throws {
        let (x, u) = try made(); defer { try? FileManager.default.removeItem(at: u) }
        let big = u.appendingPathComponent("big.png"); try save(picture(4000, 1000), big)
        let a = try x.addPicture(big); try FileManager.default.removeItem(at: big)
        let got = try #require(x.picture(a)); #expect(got.width == 3000 && got.height == 750)
        let small = u.appendingPathComponent("small.png"); try save(picture(30, 20), small)
        let b = try x.addPicture(small); x.removePictures(except: b)
        #expect(x.picture(a) == nil && x.picture(b)?.width == 30)
        let fake = u.appendingPathComponent("fake.png"); try Data("not a picture".utf8).write(to: fake)
        #expect(throws: Extras.Problem.self) { try x.addPicture(fake) }
        #expect(throws: Extras.Problem.self) { try x.addFont(fake) }
    }

    /// A font under a name that no Mac has.
    private func newFont(_ u: URL) throws -> URL {
        var d = try Data(contentsOf: URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/Chalkduster.ttf"))
        for e in [String.Encoding.utf16BigEndian, .ascii] {
            let a = "Chalkduster".data(using: e)!, b = "Qhalkduster".data(using: e)!; var from = d.startIndex
            while let r = d.range(of: a, in: from..<d.endIndex) { d.replaceSubrange(r, with: b); from = r.upperBound }
        }
        let f = u.appendingPathComponent("mine.ttf"); try d.write(to: f); return f
    }
    @Test func aNewFontCanBeAddedUsedAndRemoved() throws {
        let (x, u) = try made(); defer { try? FileManager.default.removeItem(at: u) }
        var s = CaptionStyle(); s.font = "Qhalkduster"
        #expect(s.nsFont(30).familyName != "Qhalkduster")
        let file = try newFont(u); let family = try x.addFont(file); #expect(family == "Qhalkduster")
        try FileManager.default.removeItem(at: file)
        #expect(s.nsFont(30).familyName == "Qhalkduster")
        let again = Extras(u.appendingPathComponent("app")); again.loadFonts(); #expect(again.fonts.keys.contains("Qhalkduster")) // After a restart.
        x.removeFont(family); #expect(x.fonts.isEmpty)
        let left = try FileManager.default.contentsOfDirectory(atPath: u.appendingPathComponent("app/Fonts").path); #expect(left.isEmpty)
    }

    @Test func panelHoldsEverythingAndStaysOnScreen() throws {
        _ = NSApplication.shared
        let st = CaptionSettings(UserDefaults(suiteName: "test-\(UUID().uuidString)")!), w = CaptionWindow(settings: st); let screen = try #require(w.screen)
        st.onChange = { w.rebuild() }; w.isPlaying = true
        defer { w.panel.orderOut(nil) }
        for (meaning, width) in [(false, 0.0), (true, 0), (true, 0.5), (false, 0.3)] {
            for (size, x, y) in [(40.0, 0.5, 0.1), (100, 0, 0.02), (24, 1, 0.98)] {
                var s = CaptionStyle(); s.size = size; s.x = x; s.y = y; s.box = 0.5; s.border = 7; s.panelWidth = width
                w.hasMeanings = meaning; st.style = s
                var frames: [NSRect] = []
                for words in [["short"], ["a", "somewhat", "longer", "line", "of", "invented", "words"]] {
                    w.show(Caption(id: frames.count, words: words)); if meaning { w.explain("what the line means") }
                    let b = w.strip.backdrop.frame, inside = b.insetBy(dx: 7, dy: 7), on = w.panel.convertToScreen(b)
                    #expect(inside.contains(w.strip.line!.frame)); if let sub = w.strip.sub { #expect(inside.contains(sub.frame)) }
                    #expect(b == b.integral && w.panel.frame == w.panel.frame.integral)
                    #expect(w.strip.bounds.contains(b) && screen.frame.contains(on), "\(meaning) \(width) \(size) \(on)")
                    frames.append(on)
                }
                if width > 0 { #expect(frames[0] == frames[1]) } // A picture stays still.
            }
        }
        w.show(nil); w.rebuild(); #expect(w.strip.backdrop.alphaValue == 0)
    }

    @Test func aLongWordAlwaysFits() {
        for width in stride(from: 40.0, through: 900, by: 7.3) {
            for word in ["somewhat", "extraordinarily", "WWWWWWWWWWWWWW"] {
                var s = CaptionStyle(); s.size = 100
                #expect(LineView(Caption(id: 0, words: ["a", word]), style: s, maxWidth: width, calm: true).frame.width <= width + 36)
            }
        }
    }

    /// Pictures of the result, to look at: CAPTIONS_SHOTS=folder CAPTIONS_PICTURE=file scripts/test.sh --filter shots
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CAPTIONS_SHOTS"] != nil)) func shots() throws {
        let env = ProcessInfo.processInfo.environment, out = URL(fileURLWithPath: env["CAPTIONS_SHOTS"]!)
        let (x, u) = try made(); defer { try? FileManager.default.removeItem(at: u) }
        let old = Extras.shared; Extras.shared = x; defer { Extras.shared = old }
        let st = CaptionSettings(UserDefaults(suiteName: "test-\(UUID().uuidString)")!), w = CaptionWindow(settings: st)
        let photo = try x.addPicture(URL(fileURLWithPath: env["CAPTIONS_PICTURE"]!)), font = try x.addFont(newFont(u))
        st.onChange = { w.rebuild() }; w.isPlaying = true; w.hasMeanings = true
        var a = CaptionStyle(); a.box = 0.7; a.boxColor = "#1B2A6B"; a.border = 3; a.borderColor = "#FFD84D"; a.corner = 16
        var b = CaptionStyle(); b.image = photo; b.border = 5; b.corner = 22; b.panelWidth = 0.6; b.imageY = 0.7
        var c = CaptionStyle(); c.border = 2; c.font = font; c.corner = 30
        for (n, s) in [("colour", a), ("picture", b), ("border-font", c), ("plain", CaptionStyle())] {
            st.style = s; w.show(Caption(id: 1, words: ["aaj", "subah", "nadi", "ke", "paas"])); w.explain("this morning by the river"); w.sing(2); w.rebuild(); w.explain("this morning by the river")
            let v = w.strip, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(n).png"))
        }
        w.song = Song(title: "Paper Boats", artist: "The Invented Band", duration: 215); w.second = { 83 }
        for (n, notch, words) in [("island", Notch(width: 200, height: 38), ["aaj", "subah", "nadi", "ke", "paas"]), ("island-long", Notch(width: 200, height: 38), "this is one much longer line of words that somebody made up for a test".split(separator: " ").map(String.init)), ("island-no-notch", Notch(width: 0, height: 30), ["aaj", "subah", "nadi"]), ("island-no-words", Notch(width: 200, height: 38), [])] {
            var i = CaptionStyle(); i.island = true
            w.notch = { _ in notch }; w.hasMeanings = !words.isEmpty; st.style = i
            w.show(words.isEmpty ? nil : Caption(id: 1, words: words)); w.sing(2); w.rebuild(); w.explain("this morning by the river"); w.sing(1); w.sing(2)
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            let image = try #require(FrameTap.picture(w))
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(n).png"))
        }
        if let film = env["CAPTIONS_FILM"] { // The island through two lines, 12 pictures a second at double size.
            var i = CaptionStyle(); i.island = true; i.islandSize = 17
            w.notch = { _ in Notch(width: 190, height: 34) }; st.style = i; w.hasMeanings = true
            let start = Date(); w.second = { 83 + Date().timeIntervalSince(start) }
            let lines = [("kaagaz ki naav chali", "the paper boat set off"), ("dheere dheere nadi paar", "slowly, slowly across the river")]
            var n = 0
            for (k, l) in lines.enumerated() {
                let words = l.0.split(separator: " ").map(String.init); w.show(Caption(id: 10 + k, words: words)); w.explain(l.1)
                for f in 0..<36 {
                    w.sing(min(words.count - 1, f / 7)); RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 12))
                    let v = w.strip.island, all = w.strip.layer!, box = NSRect(x: v.frame.midX - 380, y: w.strip.bounds.maxY - 150, width: 760, height: 150)
                    let c = CGContext(data: nil, width: 1520, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    c.scaleBy(x: 2, y: 2); c.translateBy(x: -box.minX, y: -box.minY); (all.presentation() ?? all).render(in: c)
                    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: film).appendingPathComponent(String(format: "f%03d.png", n))); n += 1
                }
            }
        }
        st.style = b
        let info = AppInfo(), host = NSHostingView(rootView: CaptionSettingsView(settings: st, info: info, height: 1500))
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 1500), styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host; host.frame = win.contentLayoutRect; host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!; host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("settings.png"))
        w.panel.orderOut(nil)
    }
}
