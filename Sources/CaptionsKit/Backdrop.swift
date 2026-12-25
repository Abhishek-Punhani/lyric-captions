import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The sums behind the panel: every edge lands on a whole point, so borders stay sharp.
enum PanelMath {
    /// The part of a picture that fills `box` without stretching. The rest is cut off.
    /// `x` and `y` choose which part: 0 is left or top, 0.5 the middle, 1 right or bottom.
    static func crop(image: CGSize, box: CGSize, x: Double, y: Double) -> CGRect {
        guard image.width > 0, image.height > 0, box.width > 0, box.height > 0 else { return .zero }
        let scale = max(box.width / image.width, box.height / image.height)
        let w = min(image.width, box.width / scale), h = min(image.height, box.height / scale)
        return CGRect(x: (image.width - w) * min(max(x, 0), 1), y: (image.height - h) * min(max(y, 0), 1), width: w, height: h)
    }
    /// A rounded box. Corners never get rounder than half of the shorter side.
    static func path(_ r: CGRect, radius: Double) -> CGPath {
        let c = max(0, min(radius, r.width / 2, r.height / 2))
        return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
    }
}

/// Fonts and pictures the user adds. They are copied into the app's own folder, so moving or
/// deleting the original changes nothing.
@MainActor
final class Extras {
    static var shared = Extras(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LyricCaptions"))
    enum Problem: LocalizedError {
        case notAFont, notAPicture, tooBig
        var errorDescription: String? {
            switch self {
            case .notAFont: "This file is not a font that this Mac can use."
            case .notAPicture: "This file is not a picture that this Mac can open."
            case .tooBig: "This file is too big."
            }
        }
    }
    static let longestSide = 3000
    private let fontFolder: URL, pictureFolder: URL
    private var loaded: (name: String, image: CGImage)?

    init(_ home: URL) { fontFolder = home.appendingPathComponent("Fonts"); pictureFolder = home.appendingPathComponent("Pictures") }

    // MARK: Fonts

    /// Family name to file, for the fonts the user added.
    private(set) var fonts: [String: URL] = [:]

    private static func families(_ file: URL) -> [String] {
        let all = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] ?? []
        return all.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String }
    }
    /// Only this app sees these fonts; nothing is installed on the Mac.
    func loadFonts() {
        for f in (try? FileManager.default.contentsOfDirectory(at: fontFolder, includingPropertiesForKeys: nil)) ?? [] {
            CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
            for name in Self.families(f) { fonts[name] = f }
        }
    }
    func addFont(_ file: URL) throws -> String {
        guard (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max <= 60_000_000 else { throw Problem.tooBig }
        guard let family = Self.families(file).first else { throw Problem.notAFont }
        try FileManager.default.createDirectory(at: fontFolder, withIntermediateDirectories: true)
        let copy = fontFolder.appendingPathComponent(file.lastPathComponent)
        if copy.standardizedFileURL != file.standardizedFileURL {
            if FileManager.default.fileExists(atPath: copy.path) {
                CTFontManagerUnregisterFontsForURL(copy as CFURL, .process, nil)
                try FileManager.default.removeItem(at: copy)
            }
            try FileManager.default.copyItem(at: file, to: copy)
        }
        CTFontManagerRegisterFontsForURL(copy as CFURL, .process, nil)
        for name in Self.families(copy) { fonts[name] = copy }
        return family
    }
    func removeFont(_ family: String) {
        guard let file = fonts[family] else { return }
        CTFontManagerUnregisterFontsForURL(file as CFURL, .process, nil)
        try? FileManager.default.removeItem(at: file)
        fonts = fonts.filter { $0.value != file }
    }

    // MARK: Pictures

    /// Makes an upright copy, no larger than any screen needs, and returns its name.
    func addPicture(_ file: URL) throws -> String {
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(src) > 0,
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw Problem.notAPicture }
        guard w <= 30_000, h <= 30_000, w * h <= 250_000_000 else { throw Problem.tooBig }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), Self.longestSide)]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { throw Problem.notAPicture }
        try FileManager.default.createDirectory(at: pictureFolder, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".png"
        guard let out = CGImageDestinationCreateWithURL(pictureFolder.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw Problem.notAPicture }
        CGImageDestinationAddImage(out, image, nil)
        guard CGImageDestinationFinalize(out) else { throw Problem.notAPicture }
        return name
    }
    func picture(_ name: String) -> CGImage? {
        guard !name.isEmpty else { return nil }
        if let loaded, loaded.name == name { return loaded.image }
        guard let src = CGImageSourceCreateWithURL(pictureFolder.appendingPathComponent(name) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        loaded = (name, image)
        return image
    }
    /// Only the picture in use is kept.
    func removePictures(except name: String) {
        if loaded?.name != name { loaded = nil }
        for f in (try? FileManager.default.contentsOfDirectory(at: pictureFolder, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent != name {
            try? FileManager.default.removeItem(at: f)
        }
    }
}

/// The panel behind the lyrics: a colour or a picture, and a border around it.
final class BackdropView: NSView {
    var style = CaptionStyle() { didSet { if style != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layerContentsRedrawPolicy = .duringViewResize }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        Self.paint(c, bounds, style, picture: Extras.shared.picture(style.image))
    }

    static func paint(_ c: CGContext, _ outer: CGRect, _ s: CaptionStyle, picture: CGImage?) {
        // The picture stops where the border starts, so the border never hides part of it.
        let inner = outer.insetBy(dx: s.border, dy: s.border)
        guard inner.width > 0, inner.height > 0 else { return }
        let hole = PanelMath.path(inner, radius: s.corner - s.border)
        c.saveGState()
        c.addPath(hole); c.clip()
        if let picture {
            let part = PanelMath.crop(image: CGSize(width: picture.width, height: picture.height), box: inner.size, x: s.imageX, y: s.imageY)
            // Drawn whole and clipped: cutting the picture first would round the cut to whole pixels.
            let scale = inner.width / part.width
            let size = CGSize(width: Double(picture.width) * scale, height: Double(picture.height) * scale)
            c.interpolationQuality = .high
            c.setAlpha(s.imageOpacity)
            c.draw(picture, in: CGRect(origin: CGPoint(x: inner.minX - part.minX * scale, y: inner.maxY + part.minY * scale - size.height), size: size))
        } else if s.box > 0 {
            c.setFillColor(NSColor(hex: s.boxColor).withAlphaComponent(s.box).cgColor); c.fill(inner)
        }
        c.restoreGState()
        if s.border > 0 {
            c.addPath(PanelMath.path(outer, radius: s.corner)); c.addPath(hole)
            c.setFillColor(NSColor(hex: s.borderColor).cgColor); c.fillPath(using: .evenOdd)
        }
    }
}
