import Foundation
import Testing
@testable import LyricsCore

// All lyrics and song names here are invented.

@Suite struct LRCTests {
    @Test func parsesLinesTagsAndFractions() throws {
        let sheet = try #require(LRCParser.parse("""
        [ti:Paper Lanterns]
        [ar:Marlo Quill]
        [00:01.5]Lanterns on the water
        [00:04.25] Boats without a name
        [01:02:75]Colon fraction
        [01:00:03.5]Hour form
        not a timed line
        """))
        #expect(sheet.lines == [
            LyricLine(time: 1.5, text: "Lanterns on the water"), LyricLine(time: 4.25, text: "Boats without a name"),
            LyricLine(time: 62.75, text: "Colon fraction"), LyricLine(time: 3603.5, text: "Hour form"),
        ])
    }

    @Test func repeatedTimesAreSortedAndCRLFWorks() throws {
        let sheet = try #require(LRCParser.parse("[00:20.00][00:05.00]Chorus of kites\r\n[00:10.00]Verse\r\n"))
        #expect(sheet.lines.map(\.time) == [5, 10, 20])
        #expect(sheet.lines.map(\.text) == ["Chorus of kites", "Verse", "Chorus of kites"])
    }

    @Test func positiveOffsetShowsLinesEarlier() throws {
        #expect(try #require(LRCParser.parse("[offset:+500]\n[00:02.00]a")).lines[0].time == 1.5)
        #expect(try #require(LRCParser.parse("[offset:-500]\n[00:02.00]a")).lines[0].time == 2.5)
        #expect(try #require(LRCParser.parse("[offset:nan]\n[00:02.00]a")).lines[0].time == 2)
        #expect(try #require(LRCParser.parse("[offset:9000]\n[00:02.00]a")).lines[0].time == 0)
    }

    @Test func wordTimesGoButOtherBracketsStay() throws {
        let sheet = try #require(LRCParser.parse("[00:01.00]<00:01.00>Slow <00:01.50>river <3\n[00:02.00][Chorus] again"))
        #expect(sheet.lines.map(\.text) == ["Slow river <3", "[Chorus] again"])
    }

    @Test(arguments: ["", "plain words only", "[ar:Nobody]", "[1e3:00.00]x", "[00:99.00]x", "[-1:00]x", "[00:0x1]x", "[", "[[[[", "[00:01.00"])
    func rejectsTextWithoutValidTimes(_ text: String) { #expect(LRCParser.parse(text) == nil) }

    @Test func boundsHostileInput() throws {
        #expect(LRCParser.parse(String(repeating: "a", count: LRCParser.maxBytes + 1)) == nil)
        let many = try #require(LRCParser.parse(String(repeating: "[00:01.00]x\n", count: 5000)))
        #expect(many.lines.count == LRCParser.maxLines)
        let tags = try #require(LRCParser.parse(String(repeating: "[00:01.00]", count: 40_000) + "x"))
        #expect(tags.lines.count == LRCParser.maxLines)
        let long = try #require(LRCParser.parse("[00:01.00]" + String(repeating: "w", count: 5000)))
        #expect(long.lines[0].text.count == LRCParser.maxLineLength)
    }

    @Test func removesControlAndDirectionCharacters() {
        #expect(LRCParser.cleanText("a\u{0}b\u{1B}[31m\u{202E}c\u{2066}d\te") == "ab[31mcd e")
    }

    @Test func findsLines() {
        let s = LyricSheet(lines: [.init(time: 2, text: "a"), .init(time: 5, text: "b"), .init(time: 5, text: "c")])
        #expect(s.index(at: 1.99) == nil)
        #expect(s.index(at: 2) == 0)
        #expect(s.index(at: 5) == 2)
        #expect(s.index(at: 99) == 2)
        #expect(s.nextChange(after: 0) == 2)
        #expect(s.nextChange(after: 2) == 5)
        #expect(s.nextChange(after: 5) == nil)
    }
}

@Suite struct CursorTests {
    @Test func cursorIgnoresJitterButFollowsSeeks() {
        let s = LyricSheet(lines: [.init(time: 1, text: "a"), .init(time: 5, text: "b"), .init(time: 9, text: "c")])
        var c = LyricCursor()
        #expect(c.advance(to: 5.01, in: s) == 1)
        #expect(c.advance(to: 4.95, in: s) == 1) // No flash of the old line.
        #expect(c.advance(to: 9.5, in: s) == 2)
        #expect(c.advance(to: 1.5, in: s) == 0) // Seek back.
        #expect(c.advance(to: 0, in: s) == nil) // Song restarted.
    }
}

@Suite struct MatchingTests {
    let song = Track(id: "1", title: "Paper Lanterns", artist: "Marlo Quill", album: "Harbour", duration: 200)

    private func score(_ title: String, _ artist: String, _ duration: Double = 200, on track: Track? = nil) -> Double {
        LyricsMatcher.score(track: track ?? song, title: title, artist: artist, duration: duration)
    }

    @Test func acceptsTheSameRecording() {
        #expect(score("Paper Lanterns", "Marlo Quill") == 1)
        for (t, a, d) in [("paper lanterns", "MARLO QUILL", 201.0), ("Paper Lanterns (feat. Ida Fenn)", "Marlo Quill", 200),
                          ("Paper Lanterns - Remastered 2011", "Marlo Quill", 201), ("Paper Lanterns", "Marlo Quill & Ida Fenn", 200),
                          ("Páper Lanterns", "Marlo Quill", 200), ("Paper Lantern", "Marlo Quill", 200)] {
            #expect(score(t, a, d) >= LyricsMatcher.acceptance, "\(t) / \(a)")
        }
    }

    @Test func refusesOtherRecordings() {
        for (t, a, d) in [("Paper Lanterns (Live)", "Marlo Quill", 200.0), ("Paper Lanterns - Acoustic", "Marlo Quill", 200),
                          ("Paper Lanterns (Night Remix)", "Marlo Quill", 200), ("Paper Lanterns", "The Tin Owls", 200),
                          ("Paper Lanterns", "Marlo Quill", 220), ("Paper Planes", "Marlo Quill", 200), ("", "", 200)] {
            #expect(score(t, a, d) < LyricsMatcher.acceptance, "\(t) / \(a)")
        }
    }

    @Test func worksForOtherScripts() {
        let t = Track(id: "2", title: "紙の灯籠", artist: "青い港", duration: 180)
        #expect(score("紙の灯籠", "青い港", 180, on: t) == 1)
        #expect(score("夜の電車", "青い港", 180, on: t) == 0)
    }

    @Test func splitsTitles() {
        #expect(Normalize.title("Paper Lanterns (feat. X) [Live at Dock 9]") == .init(base: "paper lanterns", versions: ["live"]))
        #expect(Normalize.title("(Not) Going Home") == .init(base: "not going home", versions: []))
        #expect(Normalize.title("Tide (Original Mix)").versions.isEmpty)
        #expect(Normalize.title("Self-Portrait - Part Two").base == "self portrait part two")
        #expect(Normalize.searchableTitle("Páper Lanterns - Remastered 2011") == "Páper Lanterns")
        #expect(Normalize.searchableTitle("(Live)") == "(Live)")
        #expect(Normalize.artists("The Tin Owls, Marlo Quill & Ida Fenn") == ["tin owls", "marlo quill", "ida fenn"])
    }
}

/// A guess at an encoding is judged by the text that comes out, never by "it decoded".
@Suite struct TextDecodingTests {
    static let line = "[00:01.00]Café by the sea\n[00:04.00]Boats without a name\n"
    private static func cf(_ e: CFStringEncodings) -> String.Encoding {
        .init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(e.rawValue)))
    }

    /// Both lengths matter: an even number of bytes is what used to pass for UTF-16.
    @Test(arguments: ["", "!"]) func oldWindowsFileIsNotReadAsUTF16(_ end: String) throws {
        let text = "[00:01.00]Caf\u{e9} by the sea" + end
        let data = try #require(text.data(using: .windowsCP1252))
        #expect(TextDecoding.decode(data) == text)
    }

    @Test func unicodeWithAndWithoutMarks() throws {
        let plain = Data(Self.line.utf8)
        #expect(TextDecoding.decode(plain) == Self.line)
        #expect(TextDecoding.decode(Data([0xEF, 0xBB, 0xBF]) + plain) == Self.line)
        for (order, mark) in [(String.Encoding.utf16LittleEndian, [UInt8]([0xFF, 0xFE])), (.utf16BigEndian, [0xFE, 0xFF])] {
            let body = try #require(Self.line.data(using: order))
            #expect(TextDecoding.decode(body) == Self.line)
            #expect(TextDecoding.decode(Data(mark) + body) == Self.line)
        }
        // Mostly non-ASCII text still has the zero bytes of its time tags.
        let kana = "[00:01.00]紙の灯籠が港に浮かぶ\n[00:04.00]船の数を数えて\n"
        #expect(TextDecoding.decode(try #require(kana.data(using: .utf16LittleEndian))) == kana)
        #expect(TextDecoding.decode(try #require(kana.data(using: .utf16BigEndian))) == kana)
    }

    @Test func regionalEncodings() throws {
        let samples: [(String, String.Encoding, String)] = [
            ("German", .windowsCP1252, "[00:01.00]Straßen im Regen, müde Schuhe\n[00:04.00]Über die Brücke\n"),
            ("Spanish", .windowsCP1252, "[00:01.00]Señales en el río\n"),
            ("curly quote", .windowsCP1252, "[00:01.00]The boats don\u{2019}t wait\n"),
            ("Russian", .windowsCP1251, "[00:01.00]Бумажные фонари над заливом\n[00:04.00]Считаю лодки\n"),
            ("Japanese", .shiftJIS, "[00:01.00]紙の灯籠が港に浮かぶ\n[00:04.00]船の数を数えて\n"),
            ("simplified Chinese", Self.cf(.GB_18030_2000), "[00:01.00]纸灯笼漂在港口\n[00:04.00]数着远去的小船\n"),
            ("traditional Chinese", Self.cf(.big5), "[00:01.00]紙燈籠漂在港口\n[00:04.00]數著遠去的小船\n"),
            ("Korean", Self.cf(.EUC_KR), "[00:01.00]종이 등불이 항구에 떠 있네\n[00:04.00]떠나는 배를 세어 본다\n"),
        ]
        for (name, encoding, text) in samples {
            let data = try #require(text.data(using: encoding), "\(name)")
            #expect(TextDecoding.decode(data) == text, "\(name)")
        }
    }

    /// Damaged or hostile files must end in some answer, and the parser's own limits still apply.
    @Test func anyBytesAreSurvivable() {
        var rng = SystemRandomNumberGenerator()
        for n in 0..<400 {
            let bytes = Data((0..<(n % 97)).map { _ in UInt8.random(in: 0...255, using: &rng) })
            _ = TextDecoding.decode(bytes).flatMap(LRCParser.parse)
            _ = TextDecoding.decode(Data(Self.line.utf8.prefix(n % 40)) + bytes).flatMap(LRCParser.parse)
        }
        #expect(TextDecoding.decode(Data()) == "")
    }
}

@Suite struct SimilarityTests {
    /// Counts shared letter pairs with repeats: "aaaa" has three pairs "aa", "aa" has one.
    @Test func pairsAreCountedNotJustPresent() {
        #expect(Normalize.similarity("aaaa", "aa") == 0.5)
        #expect(Normalize.similarity("night", "nacht") == 0.25)
        #expect(Normalize.similarity("a", "a") == 1 && Normalize.similarity("a", "b") == 0 && Normalize.similarity("", "") == 0)
    }
}
