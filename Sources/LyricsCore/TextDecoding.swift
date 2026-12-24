import Foundation

/// Turns the bytes of a lyrics file into text. Nothing in a plain file says which encoding it uses,
/// so the checks run from the one that is hardest to pass by accident to the one that is a guess.
public enum TextDecoding {
    public static func decode(_ data: Data) -> String? {
        // 1. A byte order mark is an explicit label.
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(data: data.dropFirst(3), encoding: .utf8) }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        // 2. UTF-16 without a mark. Almost any bytes are "valid" UTF-16, so being valid proves nothing.
        // Timed lyrics are full of ASCII digits, though, and in UTF-16 each of those has a zero byte.
        if let order = utf16Order(data) { return String(data: data, encoding: order) }
        // 3. UTF-8 has strict rules for every byte above 127. Other encodings almost never satisfy them.
        if let text = String(data: data, encoding: .utf8) { return text }
        // 4. An older regional encoding: a statistical guess, limited to the common ones.
        var text: NSString?
        let found = NSString.stringEncoding(for: data, encodingOptions: [
            .suggestedEncodingsKey: regional.map { NSNumber(value: $0.rawValue) },
            .useOnlySuggestedEncodingsKey: true, .allowLossyKey: false,
        ], convertedString: &text, usedLossyConversion: nil)
        if found != 0, let text { return text as String }
        return String(data: data, encoding: .isoLatin1) // Accepts every byte, so it must come last.
    }

    private static func utf16Order(_ data: Data) -> String.Encoding? {
        let sample = Array(data.prefix(4096))
        guard sample.count >= 4 else { return nil }
        var zeros = (even: 0, odd: 0)
        for (i, byte) in sample.enumerated() where byte == 0 { if i % 2 == 0 { zeros.even += 1 } else { zeros.odd += 1 } }
        let enough = max(2, sample.count / 20)
        if zeros.odd >= enough, zeros.even * 10 <= zeros.odd { return .utf16LittleEndian }
        if zeros.even >= enough, zeros.odd * 10 <= zeros.even { return .utf16BigEndian }
        return nil
    }

    static let regional: [String.Encoding] = [
        .windowsCP1252, .windowsCP1251, .shiftJIS, cf(.GB_18030_2000), cf(.big5), cf(.EUC_KR),
    ]
    private static func cf(_ e: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(e.rawValue)))
    }
}
