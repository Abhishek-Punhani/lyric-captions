import AppKit
import Carbon.HIToolbox
import KeyShortcuts
import SwiftUI

enum CaptionMotion: String, Codable, CaseIterable, Identifiable, Sendable {
    case karaoke, pop, slide, fade, none
    var id: Self { self }
    var name: String {
        switch self {
        case .karaoke: "Highlight each word"
        case .pop: "Words pop in"
        case .slide: "Line slides up"
        case .fade: "Line fades in"
        case .none: "No animation"
        }
    }
}

/// How the captions look and where they sit. Positions are fractions of the display.
struct CaptionStyle: Codable, Equatable, Sendable {
    var font = "" // Empty is the system font.
    var size = 40.0
    var bold = true
    var capitals = false
    var text = "#FFFFFF", highlight = "#FFD84D", outline = "#000000"
    var outlineWidth = 3.0
    var shadow = true
    var box = 0.0, boxColor = "#000000" // Opacity and colour of the panel; 0 is no colour.
    var image = "", imageOpacity = 1.0 // A picture in the app's folder, used instead of the colour.
    var imageX = 0.5, imageY = 0.5 // Which part of a picture shows when it is bigger than the panel.
    var panelWidth = 0.0 // Share of the display; 0 fits the words.
    var border = 0.0, borderColor = "#FFFFFF", corner = 10.0 // Points. The border is inside the panel's edge.
    var motion = CaptionMotion.karaoke
    var x = 0.5, y = 0.1
    var island = false, islandSize = 15.0, islandTitle = true // Small lyrics around the notch, instead of the floating line.
    var display = ""
    var subText = "#FFFFFF", subSize = 0.6 // The translation: colour, and size compared with the lyrics.
    var lead = 0.15

    /// Values can come from an edited or damaged settings file.
    var checked: CaptionStyle {
        var s = self
        func fit(_ v: Double, _ r: ClosedRange<Double>, _ d: Double) -> Double { v.isFinite ? min(max(v, r.lowerBound), r.upperBound) : d }
        s.size = fit(size, 16...120, 40); s.outlineWidth = fit(outlineWidth, 0...10, 3); s.box = fit(box, 0...1, 0)
        s.x = fit(x, 0...1, 0.5); s.y = fit(y, 0.02...0.98, 0.1); s.lead = fit(lead, -5...5, 0.15); s.subSize = fit(subSize, 0.3...1, 0.6)
        s.islandSize = fit(islandSize, 11...28, 15).rounded()
        s.border = fit(border, 0...20, 0).rounded(); s.corner = fit(corner, 0...60, 10).rounded()
        s.imageOpacity = fit(imageOpacity, 0.05...1, 1); s.imageX = fit(imageX, 0...1, 0.5); s.imageY = fit(imageY, 0...1, 0.5)
        if image.contains("/") || image.hasPrefix(".") { s.image = "" }
        s.panelWidth = fit(panelWidth, 0...1, 0)
        // A picture needs a steady panel. One that followed the words would jump with every line.
        if !s.image.isEmpty, s.panelWidth == 0 { s.panelWidth = 0.6 }
        if s.panelWidth > 0 { s.panelWidth = max(0.2, s.panelWidth) }
        return s
    }
    var hasPanel: Bool { box > 0 || border > 0 || !image.isEmpty }

    /// Settings saved by an older version lack the newer entries. Those get their standard values,
    /// and everything the user chose stays.
    static func load(_ data: Data?) -> CaptionStyle {
        let standard = CaptionStyle()
        guard let data, let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let base = try? JSONEncoder().encode(standard), var all = (try? JSONSerialization.jsonObject(with: base)) as? [String: Any] else { return standard }
        all.merge(saved) { $1 }
        guard let merged = try? JSONSerialization.data(withJSONObject: all) else { return standard }
        return ((try? JSONDecoder().decode(CaptionStyle.self, from: merged)) ?? standard).checked
    }

    func nsFont(_ size: Double) -> NSFont {
        let base = font.isEmpty ? NSFont.systemFont(ofSize: size, weight: bold ? .heavy : .medium) : (NSFont(name: font, size: size) ?? NSFontManager.shared.font(withFamily: font, traits: [], weight: 5, size: size) ?? .systemFont(ofSize: size))
        guard !font.isEmpty, bold else { return base }
        return NSFontManager.shared.convert(base, toHaveTrait: .boldFontMask)
    }
}

extension NSColor {
    convenience init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        self.init(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1)
    }
    var hex: String {
        guard let c = usingColorSpace(.sRGB) else { return "#FFFFFF" }
        func b(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", b(c.redComponent), b(c.greenComponent), b(c.blueComponent))
    }
}

/// What a key combination can do.
enum KeyAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case next, previous, playpause, translation, captions
    var id: Self { self }
    var name: String {
        switch self {
        case .next: "Next song"
        case .previous: "Previous song"
        case .playpause: "Play or pause"
        case .translation: "Translation on or off"
        case .captions: "Lyrics on or off"
        }
    }
    var standard: KeyCombo {
        let key = switch self {
        case .next: kVK_ANSI_N
        case .previous: kVK_ANSI_B
        case .playpause: kVK_ANSI_P
        case .translation: kVK_ANSI_T
        case .captions: kVK_ANSI_L
        }
        return KeyCombo(keyCode: UInt32(key), modifiers: UInt32(controlKey | optionKey))
    }
}

@MainActor
final class CaptionSettings: ObservableObject {
    private let store: UserDefaults
    @Published var style: CaptionStyle { didSet { store.set(try? JSONEncoder().encode(style), forKey: "style"); onChange?() } }
    @Published var captionsOn: Bool { didSet { store.set(captionsOn, forKey: "captionsOn"); onChange?() } }
    @Published var hoverButtons: Bool { didSet { store.set(hoverButtons, forKey: "hoverButtons"); onChange?() } }
    @Published var islandButtons: Bool { didSet { store.set(islandButtons, forKey: "islandButtons"); onChange?() } }
    @Published var online: Bool { didSet { store.set(online, forKey: "online"); onOnline?() } }
    @Published var translate: Bool { didSet { store.set(translate, forKey: "translate"); onTranslate?() } }
    @Published var englishLetters: Bool { didSet { store.set(englishLetters, forKey: "englishLetters"); onLetters?() } }
    @Published var keysOn: Bool { didSet { store.set(keysOn, forKey: "keysOn"); onKeys?() } }
    @Published var keys: [KeyAction: KeyCombo] { didSet { store.set(try? JSONEncoder().encode(keys), forKey: "keys"); onKeys?() } }
    var onTranslate: (() -> Void)?
    var onLetters: (() -> Void)?
    var onKeys: (() -> Void)?
    var onChange: (() -> Void)?
    var onOnline: (() -> Void)?

    init(_ store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: ["captionsOn": true, "hoverButtons": true, "online": true, "translate": true, "englishLetters": true, "keysOn": true])
        style = CaptionStyle.load(store.data(forKey: "style"))
        captionsOn = store.bool(forKey: "captionsOn")
        hoverButtons = store.bool(forKey: "hoverButtons")
        // Before 0.3.0 one switch was for both the line and the island.
        islandButtons = store.object(forKey: "islandButtons") == nil ? store.bool(forKey: "hoverButtons") : store.bool(forKey: "islandButtons")
        online = store.bool(forKey: "online")
        translate = store.bool(forKey: "translate")
        englishLetters = store.bool(forKey: "englishLetters")
        keysOn = store.bool(forKey: "keysOn")
        let saved = store.data(forKey: "keys").flatMap { try? JSONDecoder().decode([KeyAction: KeyCombo].self, from: $0) } ?? [:]
        keys = Dictionary(uniqueKeysWithValues: KeyAction.allCases.map { ($0, saved[$0] ?? $0.standard) })
    }
}
