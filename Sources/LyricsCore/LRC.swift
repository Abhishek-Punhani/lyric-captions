import Foundation

public struct LyricLine: Equatable, Sendable {
    public var time: Double
    public var text: String
    public init(time: Double, text: String) { self.time = time; self.text = text }
}

/// Timed lyrics, sorted by time.
public struct LyricSheet: Equatable, Sendable {
    public let lines: [LyricLine]

    public init(lines: [LyricLine]) {
        // Swift's sort is not guaranteed stable, so keep file order for equal times explicitly.
        self.lines = lines.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
    }

    /// Index of the line being sung at `position`, or nil before the first line.
    public func index(at position: Double) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    /// Time of the first line that starts strictly after `position`.
    public func nextChange(after position: Double) -> Double? {
        let next = (index(at: position) ?? -1) + 1
        return next < lines.count ? lines[next].time : nil
    }
}

/// Parses LRC text. Lyrics come from the internet or from files, so the input is untrusted:
/// size, line count and line length are bounded and control characters are removed.
public enum LRCParser {
    public static let maxBytes = 512 * 1024
    public static let maxLines = 3000
    public static let maxLineLength = 400

    /// Returns nil when the text holds no timed line.
    public static func parse(_ text: String) -> LyricSheet? {
        guard text.utf8.count <= maxBytes else { return nil }
        var lines: [LyricLine] = []
        var offset = 0.0

        for raw in text.split(whereSeparator: \.isNewline) {
            var rest = raw.drop(while: { $0.isWhitespace || $0 == "\u{FEFF}" })
            var times: [Double] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = parseTime(tag) {
                    times.append(time)
                } else if times.isEmpty, let colon = tag.firstIndex(of: ":"), tag.first?.isLetter == true {
                    if tag[..<colon].lowercased() == "offset",
                       let ms = Double(tag[tag.index(after: colon)...].trimmingCharacters(in: .whitespaces)),
                       ms.isFinite, abs(ms) <= 60_000 {
                        offset = ms / 1000
                    }
                } else {
                    break // "[Chorus]" after a timestamp is lyric text, not a tag.
                }
                rest = rest[rest.index(after: close)...].drop(while: \.isWhitespace)
            }
            guard !times.isEmpty else { continue }
            let clean = cleanText(removeWordTimes(rest))
            for time in times {
                lines.append(LyricLine(time: time, text: clean))
                if lines.count >= maxLines { return finish(lines, offset) }
            }
        }
        return lines.isEmpty ? nil : finish(lines, offset)
    }

    /// A positive `[offset:]` makes the lyrics appear sooner.
    private static func finish(_ lines: [LyricLine], _ offset: Double) -> LyricSheet {
        LyricSheet(lines: lines.map { LyricLine(time: max(0, $0.time - offset), text: $0.text) })
    }

    /// `mm:ss`, `mm:ss.xx`, `mm:ss:xx` or `hh:mm:ss.xx`. Digits only, so "1e9" and "nan" are refused.
    static func parseTime(_ tag: Substring) -> Double? {
        let parts = tag.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        func whole(_ s: Substring, _ maxDigits: Int) -> Double? {
            guard (1...maxDigits).contains(s.count), s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Double(s)
        }
        func seconds(_ s: Substring) -> Double? {
            let p = s.split(separator: ".", omittingEmptySubsequences: false)
            guard (1...2).contains(p.count), let w = whole(p[0], 2), w < 60 else { return nil }
            guard p.count == 2 else { return w }
            guard let f = whole(p[1], 3) else { return nil }
            return w + f / pow(10, Double(p[1].count))
        }
        switch parts.count {
        case 2:
            guard let m = whole(parts[0], 3), let s = seconds(parts[1]) else { return nil }
            return m * 60 + s
        case 3:
            if parts[2].contains(".") {
                guard let h = whole(parts[0], 2), let m = whole(parts[1], 2), m < 60, let s = seconds(parts[2]) else { return nil }
                return h * 3600 + m * 60 + s
            }
            guard let m = whole(parts[0], 3), let s = whole(parts[1], 2), s < 60, let f = whole(parts[2], 3) else { return nil }
            return m * 60 + s + f / pow(10, Double(parts[2].count))
        default:
            return nil
        }
    }

    /// Drops enhanced-LRC word times such as `<00:12.34>` and keeps other angle brackets.
    static func removeWordTimes(_ line: Substring) -> String {
        var out = ""
        var i = line.startIndex
        while i < line.endIndex {
            if line[i] == "<", let close = line[i...].firstIndex(of: ">"),
               parseTime(line[line.index(after: i)..<close]) != nil {
                i = line.index(after: close)
            } else {
                out.append(line[i])
                i = line.index(after: i)
            }
        }
        return out
    }

    /// One display line: no control characters, no bidirectional overrides that could disguise text.
    public static func cleanText(_ s: String) -> String {
        var scalars = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if u == "\t" { scalars.append(" "); continue }
            if u.properties.generalCategory == .control { continue }
            if (0x202A...0x202E).contains(u.value) || (0x2066...0x2069).contains(u.value) { continue }
            scalars.append(u)
        }
        let joined = String(scalars).split(separator: " ").joined(separator: " ")
        return String(joined.prefix(maxLineLength))
    }
}
