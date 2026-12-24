import Foundation

public enum Normalize {
    /// Lower-case, no accents, no width variants, punctuation turned into single spaces.
    public static func fold(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var out = ""
        for c in folded {
            if c.isLetter || c.isNumber { out.append(c) }
            else if c == "&" { out += " and " }
            else if c == "'" || c == "\u{2019}" { continue } // don't == dont
            else { out.append(" ") }
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    /// Words that mean a different recording. "Song (Live)" must not get the lyrics of "Song".
    private static let versionWords: Set<String> = [
        "live", "acoustic", "remix", "mix", "instrumental", "karaoke", "cover", "demo",
        "slowed", "sped", "nightcore", "unplugged", "orchestral", "edit", "reprise",
    ]
    /// Words that only decorate the same recording.
    private static let decorations: Set<String> = [
        "feat", "ft", "featuring", "with", "remaster", "remastered", "deluxe", "explicit", "clean",
        "mono", "stereo", "bonus", "anniversary", "from", "version", "single", "album", "original",
    ]

    public struct Title: Equatable, Sendable {
        public var base: String
        public var versions: Set<String>
    }

    /// Splits "Name (feat. X) - Live" into the folded base name and its version words.
    public static func title(_ raw: String) -> Title {
        var base = raw
        var versions: Set<String> = []

        func absorb(_ segment: String) -> Bool {
            let words = Set(fold(segment).split(separator: " ").map(String.init))
            var found = words.intersection(versionWords)
            if words.contains("original") { found.remove("mix") } // "Original Mix" is the plain recording.
            versions.formUnion(found)
            return !found.isEmpty || !words.isDisjoint(with: decorations)
        }
        for (open, close) in [("(", ")"), ("[", "]")] {
            var from = base.startIndex
            while let o = base.range(of: open, range: from..<base.endIndex),
                  let c = base.range(of: close, range: o.upperBound..<base.endIndex) {
                if o.lowerBound > base.startIndex, absorb(String(base[o.upperBound..<c.lowerBound])) {
                    let resume = base.distance(from: base.startIndex, to: o.lowerBound)
                    base.removeSubrange(o.lowerBound..<c.upperBound)
                    from = base.index(base.startIndex, offsetBy: resume)
                } else {
                    from = c.upperBound
                }
            }
        }
        while let dash = base.range(of: " - ", options: .backwards), absorb(String(base[dash.upperBound...])) {
            base = String(base[..<dash.lowerBound])
        }
        if let feat = base.range(of: #"\s(feat\.?|ft\.|featuring)\s.+$"#, options: [.regularExpression, .caseInsensitive]) {
            base.removeSubrange(feat)
        }
        return Title(base: fold(base), versions: versions)
    }

    /// Title with decorations removed but case and accents kept, for sending to a search.
    public static func searchableTitle(_ raw: String) -> String {
        let wanted = title(raw).base
        // Keep the longest prefix of the original that folds to the base name.
        var candidate = String(raw.prefix(200))
        while fold(candidate) != wanted, !candidate.isEmpty { candidate.removeLast() }
        while let last = candidate.last, " -–—([".contains(last) { candidate.removeLast() }
        return candidate.isEmpty ? raw : candidate
    }

    public static func artists(_ raw: String) -> Set<String> {
        let marked = raw.replacingOccurrences(
            of: #"\s*(,|;|/|&|\+|\sx\s|\sand\s|\sfeat\.?\s|\sft\.?\s|\sfeaturing\s|\swith\s)\s*"#,
            with: "\u{1F}", options: [.regularExpression, .caseInsensitive])
        let parts = marked.split(separator: "\u{1F}").map { fold(String($0)) }.map(dropThe).filter { !$0.isEmpty }
        return Set(parts)
    }

    static func dropThe(_ s: String) -> String { s.hasPrefix("the ") ? String(s.dropFirst(4)) : s }

    /// Dice similarity over character pairs, 0...1. Works for any script and tolerates typos.
    public static func similarity(_ a: String, _ b: String) -> Double { similarity(Pairs(a), Pairs(b)) }

    /// A text with its character pairs worked out in advance, so that comparing it many times is cheap.
    struct Pairs: Equatable, Sendable {
        let text: String
        /// One number for each pair of neighbouring characters, sorted.
        let codes: [UInt64]

        init(_ text: String) {
            self.text = text
            // Almost every character is one scalar. The rare longer ones (emoji) are mixed into one number.
            let c = text.lazy.filter { $0 != " " }.map { $0.unicodeScalars.reduce(UInt32(0)) { $0 &* 31 &+ $1.value } }
            codes = zip(c, c.dropFirst()).map { UInt64($0) << 32 | UInt64($1) }.sorted()
        }
    }

    static func similarity(_ a: Pairs, _ b: Pairs) -> Double {
        if a.text == b.text { return a.text.isEmpty ? 0 : 1 }
        guard !a.codes.isEmpty, !b.codes.isEmpty else { return 0 }
        // Both lists are sorted, so one walk along the two finds every shared pair.
        var i = 0, j = 0, shared = 0
        while i < a.codes.count, j < b.codes.count {
            if a.codes[i] == b.codes[j] { shared += 1; i += 1; j += 1 }
            else if a.codes[i] < b.codes[j] { i += 1 } else { j += 1 }
        }
        return 2 * Double(shared) / Double(a.codes.count + b.codes.count)
    }
}
