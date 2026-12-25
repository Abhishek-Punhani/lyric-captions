import Foundation

/// Writes lyrics in English letters. This changes the letters, not the language.
public enum Romanizer {
    /// How easily a text can be read in English letters: 2 already is, 1 converts well, 0 does not.
    public static func ease(_ text: String) -> Int {
        var latin = 0, hindi = 0, other = 0
        for u in text.unicodeScalars where u.properties.isAlphabetic {
            if u.value < 0x0250 { latin += 1 } else if (0x0900...0x097F).contains(u.value) { hindi += 1 } else { other += 1 }
        }
        let all = latin + hindi + other
        guard all > 0 else { return 0 }
        return latin * 10 >= all * 8 ? 2 : hindi > other ? 1 : 0
    }

    public static func line(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { $0.value >= 0x0370 && $0.properties.isAlphabetic }) else { return text }
        var out = "", word: [Unicode.Scalar] = []
        func flush() { if !word.isEmpty { out += hindi(word); word = [] } }
        for u in text.unicodeScalars {
            if (0x0900...0x0963).contains(u.value) || (0x0970...0x097F).contains(u.value) { word.append(u); continue }
            // An invisible joiner only changes the shape of Hindi letters.
            if u.value == 0x200C || u.value == 0x200D { continue }
            flush()
            if u.value == 0x0964 || u.value == 0x0965 { out += "."; continue }
            out.unicodeScalars.append(u)
        }
        flush()
        guard out.unicodeScalars.contains(where: { $0.value >= 0x0370 && $0.properties.isAlphabetic }) else { return out }
        // Arabic, Urdu and Hebrew leave out short vowels, and Japanese characters need a dictionary:
        // converting them letter by letter gives nonsense, so those stay as they are.
        if out.unicodeScalars.contains(where: { u in (0x0590...0x08FF).contains(u.value) || (0x3040...0x30FF).contains(u.value) || (0xFB1D...0xFEFC).contains(u.value) }) { return out }
        return (out.applyingTransform(.toLatin, reverse: false) ?? out).applyingTransform(.stripDiacritics, reverse: false) ?? out
    }

    // MARK: Hindi

    private static let common = ["में": "mein", "मैं": "main", "यह": "yeh", "वह": "woh", "वो": "wo", "है": "hai", "हैं": "hain", "नहीं": "nahin", "पहला": "pehla", "पहले": "pehle",
                                 "पहली": "pehli", "कहना": "kehna", "रहना": "rehna", "कहते": "kehte", "रहते": "rehte", "कहता": "kehta", "रहता": "rehta", "कहती": "kehti", "रहती": "rehti",
                                 "क्या": "kya", "हुआ": "hua", "हुई": "hui", "हुए": "hue"]
    private static let consonants: [Character: String] = [
        "क": "k", "ख": "kh", "ग": "g", "घ": "gh", "ङ": "n", "च": "ch", "छ": "chh", "ज": "j", "झ": "jh", "ञ": "n", "ट": "t", "ठ": "th", "ड": "d", "ढ": "dh", "ण": "n",
        "त": "t", "थ": "th", "द": "d", "ध": "dh", "न": "n", "प": "p", "फ": "ph", "ब": "b", "भ": "bh", "म": "m", "य": "y", "र": "r", "ल": "l", "व": "v",
        "श": "sh", "ष": "sh", "स": "s", "ह": "h", "ळ": "l"]
    private static let dotted: [Character: String] = ["क": "q", "ख": "kh", "ग": "g", "ज": "z", "ड": "d", "ढ": "dh", "फ": "f"]
    private static let vowels: [Character: String] = ["अ": "a", "आ": "A", "इ": "i", "ई": "I", "उ": "u", "ऊ": "U", "ऋ": "ri", "ए": "e", "ऐ": "ai", "ओ": "o", "औ": "au", "ऑ": "o", "ऍ": "e"]
    private static let signs: [Character: String] = ["ा": "A", "ि": "i", "ी": "I", "ु": "u", "ू": "U", "ृ": "ri", "े": "e", "ै": "ai", "ो": "o", "ौ": "au", "ॉ": "o", "ॅ": "e"]

    private struct Sound { var consonant = "", vowel = "a", nasal = false, isGuess = true, isJoined = false }

    private static func hindi(_ scalars: [Unicode.Scalar]) -> String {
        // Dotted letters come either as one character or as a letter plus a dot. Make it always two.
        let word = String(String.UnicodeScalarView(scalars)).decomposedStringWithCanonicalMapping
        if let known = common.first(where: { $0.key.decomposedStringWithCanonicalMapping == word }) { return known.value }
        var s: [Sound] = []
        var last: Character = " "
        for u in word.unicodeScalars {
            let c = Character(u)
            if let k = consonants[c] { s.append(Sound(consonant: k)) }
            else if let v = vowels[c] { s.append(Sound(vowel: v, isGuess: false)) }
            else if let v = signs[c], !s.isEmpty { s[s.count - 1].vowel = v; s[s.count - 1].isGuess = false }
            else if c == "्", !s.isEmpty { s[s.count - 1].vowel = ""; s[s.count - 1].isGuess = false; s[s.count - 1].isJoined = true }
            else if c == "़", let d = dotted[last], !s.isEmpty { s[s.count - 1].consonant = d }
            else if c == "ं" || c == "ँ", !s.isEmpty { s[s.count - 1].nasal = true }
            else if u.value >= 0x0966, u.value <= 0x096F { s.append(Sound(consonant: String(u.value - 0x0966), vowel: "", isGuess: false)) }
            last = c
        }
        dropSilentVowels(&s)
        return spell(s)
    }

    /// Written Hindi has an unwritten "a" after every bare consonant, but many are not spoken:
    /// the last one, and one between two spoken syllables ("dhadakana" is said "dhadkan").
    private static func dropSilentVowels(_ s: inout [Sound]) {
        guard s.count > 1 else { return }
        if s[s.count - 1].isGuess, !s[s.count - 1].nasal { s[s.count - 1].vowel = "" }
        guard s.count > 2 else { return }
        for i in stride(from: s.count - 2, through: 1, by: -1) where s[i].isGuess && !s[i].nasal {
            if !s[i - 1].vowel.isEmpty, !s[i + 1].vowel.isEmpty, !s[i + 1].consonant.isEmpty { s[i].vowel = "" }
        }
    }

    private static func spell(_ s: [Sound]) -> String {
        var out = "", syllable = 0
        let total = s.filter { !$0.vowel.isEmpty }.count
        for (i, x) in s.enumerated() {
            var k = x.consonant
            if k == "v", x.vowel == "A" { k = "w" }
            if x.isJoined, i + 1 < s.count {
                if k == "j", s[i + 1].consonant == "n", !s[i + 1].nasal { k = "g" } // "gya", as in "gyaan"
                if k == "ch", s[i + 1].consonant.hasPrefix("ch") { k = "c" }
            }
            if i > 0, s[i - 1].isJoined, s[i - 1].consonant == "j", k == "n" { k = "y" }
            out += k
            guard !x.vowel.isEmpty else { continue }
            syllable += 1
            let closed = syllable == total && (i + 1 < s.count || x.nasal)
            switch x.vowel {
            case "A": out += closed || (syllable == 1 && total == 2 && i + 1 < s.count) ? "aa" : "a"
            case "I": out += closed && i + 1 < s.count ? "ee" : "i"
            case "U": out += closed ? "oo" : "u"
            default: out += x.vowel
            }
            if x.nasal {
                if x.vowel == "e", i + 1 == s.count { out += "i" }
                let next = i + 1 < s.count ? s[i + 1].consonant : ""
                out += next.hasPrefix("p") || next.hasPrefix("b") || next == "m" ? "m" : "n"
            }
        }
        return out
    }
}
