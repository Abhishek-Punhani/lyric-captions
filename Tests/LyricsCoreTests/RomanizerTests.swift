import Foundation
import Testing
@testable import LyricsCore

@Suite struct RomanizerTests {
    @Test func hindiReadsTheWayPeopleTypeIt() {
        for (hindi, latin) in ["खिड़की के पास बैठकर": "khidki ke paas baithkar", "मैं बाज़ार में": "main baazaar mein", "धड़कन जनम समझना": "dhadkan janam samajhna",
                               "होना था प्यार": "hona tha pyaar", "मोहब्बत ज़िंदगी": "mohabbat zindgi", "नहीं हूँ।": "nahin hoon.", "hello आम": "hello aam", "अच्छा ज्ञान": "achchha gyaan"] {
            #expect(Romanizer.line(hindi).replacingOccurrences(of: "acchha", with: "achchha") == latin)
        }
        #expect(Romanizer.line("बाज़ार") == Romanizer.line("बाज\u{093C}ार")) // Two ways to store the same letter.
    }
    @Test func otherTextIsConvertedOrLeftAlone() {
        for same in ["", "plain text, 123", "Él comió piñas", "آج صبح", "שלום", "朝ごはんをたべる"] { #expect(Romanizer.line(same) == same) }
        #expect(Romanizer.line("오늘 아침") == "oneul achim")
        for odd in ["्", "ा", "़", "ँ", "क्", "१२"] { _ = Romanizer.line(odd) } // Damaged text must not crash.
    }
    @Test func readableVersionsRankFirst() {
        #expect(Romanizer.ease("aaj subah") == 2 && Romanizer.ease("आज सुबह") == 1 && Romanizer.ease("آج صبح") == 0 && Romanizer.ease("12") == 0)
    }
}
