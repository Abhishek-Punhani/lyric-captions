import AppKit
import LyricsCore

/// One word with an outline. It redraws only when its colour changes; movement is done by layers.
final class WordView: NSView {
    private let string: String, font: NSFont, style: CaptionStyle
    private let inset: Double
    var isLit = false { didSet { if isLit != oldValue { needsDisplay = true } } }
    let advance: Double

    init(_ s: String, font: NSFont, style: CaptionStyle) {
        string = s; self.font = font; self.style = style
        inset = (style.outlineWidth + 8).rounded(.up)
        let size = (s as NSString).size(withAttributes: [.font: font])
        advance = size.width
        super.init(frame: NSRect(x: 0, y: 0, width: size.width.rounded(.up) + inset * 2, height: size.height.rounded(.up) + inset * 2))
        wantsLayer = true
        layer?.masksToBounds = false
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Puts the word's text box, not its padding, at `x`.
    func place(x: Double, y: Double) { setFrameOrigin(NSPoint(x: x - inset, y: y - inset)) }
    var textHeight: Double { frame.height - inset * 2 }

    override func draw(_ dirty: NSRect) {
        let at = NSPoint(x: inset, y: inset), c = NSGraphicsContext.current!.cgContext
        c.setLineJoin(.round)
        if style.outlineWidth > 0 || style.shadow {
            c.saveGState()
            if style.shadow { c.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 5, color: NSColor.black.withAlphaComponent(0.75).cgColor) }
            // A stroke is centred on the letter's edge, so twice the width shows outside it.
            let color = NSColor(hex: style.outlineWidth > 0 ? style.outline : style.text)
            (string as NSString).draw(at: at, withAttributes: [.font: font, .foregroundColor: color, .strokeColor: color,
                                                               .strokeWidth: -style.outlineWidth * 2 / font.pointSize * 100])
            c.restoreGState()
        }
        (string as NSString).draw(at: at, withAttributes: [.font: font, .foregroundColor: NSColor(hex: isLit ? style.highlight : style.text)])
    }

    /// Scales around the middle of the word; AppKit fixes a view layer's anchor at its corner.
    func pop(from: Double, peak: Double = 1.12, _ duration: Double) {
        guard let layer else { return }
        func scaled(_ s: Double) -> CATransform3D {
            let dx = bounds.width / 2, dy = bounds.height / 2
            return CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), s, s, 1), -dx, -dy, 0)
        }
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [scaled(from), scaled(peak), scaled(1)].map { NSValue(caTransform3D: $0) }
        a.keyTimes = [0, 0.45, 1]
        a.duration = duration
        a.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        layer.add(a, forKey: "pop")
    }
}

/// A whole line on one row.
final class LineView: NSView {
    private(set) var words: [WordView] = []
    private(set) var pages: [Range<Int>] = []
    let style: CaptionStyle
    private let calm: Bool
    private var current = -1

    /// The height of a line in full-size letters.
    static func height(_ s: CaptionStyle) -> Double { ("Ag" as NSString).size(withAttributes: [.font: s.nsFont(s.size)]).height.rounded(.up) + 12 }

    /// One piece of text, so it only shrinks; very long ones end in dots.
    static func oneRow(_ text: String, style: CaptionStyle, maxWidth: Double, calm: Bool) -> LineView {
        var words = text.split(separator: " ").map(String.init)
        var view = LineView(Caption(id: 0, words: words), style: style, maxWidth: maxWidth, calm: calm)
        while view.pages.count > 1, words.count > 1 {
            words = Array(words[view.pages[0].dropLast()]); if words.isEmpty { break }
            words[words.count - 1] += "…"
            view = LineView(Caption(id: 0, words: words), style: style, maxWidth: maxWidth, calm: calm)
        }
        return view
    }

    init(_ caption: Caption, style: CaptionStyle, maxWidth: Double, calm: Bool) {
        self.style = style; self.calm = calm
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        let texts = caption.words.map { style.capitals ? $0.localizedUppercase : $0 }
        let spaced = !caption.words.contains { $0.unicodeScalars.contains(where: WordTiming.isUnspaced) }
        func build(_ size: Double) -> (views: [WordView], gap: Double, width: Double) {
            let f = style.nsFont(size), gap = spaced ? (" " as NSString).size(withAttributes: [.font: f]).width : 0
            let v = texts.map { WordView($0, font: f, style: style) }
            return (v, gap, v.reduce(0) { $0 + $1.advance } + gap * Double(max(0, v.count - 1)))
        }
        // One row always: a long lyric gets smaller letters, down to 60%. An even longer one is split
        // into pages that follow the singing, and only one page shows at a time.
        var made = build(style.size)
        if made.width > maxWidth {
            let widest = made.views.map(\.advance).max() ?? 1
            let scale = min(max(maxWidth / made.width, 0.6), maxWidth / widest) * 0.99
            var size = max(8, style.size * scale)
            made = build(size)
            // Letters do not shrink exactly in step with the font size, so measure again.
            for _ in 0..<4 {
                guard let widest = made.views.map(\.advance).max(), widest > maxWidth, size > 4 else { break }
                size *= maxWidth / widest * 0.98
                made = build(size)
            }
        }
        words = made.views
        var rows: [Range<Int>] = [], start = 0, width = 0.0, widths: [Double] = []
        for (i, w) in words.enumerated() {
            if i > start, width + made.gap + w.advance > maxWidth { rows.append(start..<i); widths.append(width); start = i; width = 0 }
            width += (i > start ? made.gap : 0) + w.advance
        }
        rows.append(start..<words.count); widths.append(width)
        pages = rows
        let pad = 18.0, height = (words.first?.textHeight ?? 0) + 12
        frame.size = NSSize(width: (widths.max() ?? 0) + pad * 2, height: height)
        let rightToLeft = texts.joined().unicodeScalars.first { $0.properties.isAlphabetic }.map { (0x0590...0x08FF).contains($0.value) } ?? false
        for (row, width) in zip(rows, widths) {
            var x = rightToLeft ? (frame.width + width) / 2 : (frame.width - width) / 2
            for w in words[row] {
                if rightToLeft { x -= w.advance }
                w.place(x: x, y: 6)
                x += rightToLeft ? -made.gap : w.advance + made.gap
                addSubview(w)
            }
        }
        for (i, w) in words.enumerated() where style.motion == .pop || !pages[0].contains(i) { w.alphaValue = 0 }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func sing(_ index: Int) {
        guard index != current else { return }
        let forward = index > current
        current = index
        let page = pages.first { $0.contains(index) } ?? 0..<0
        for (i, w) in words.enumerated() {
            guard page.contains(i) else { w.alphaValue = 0; continue }
            if style.motion != .pop { w.alphaValue = 1 }
            switch style.motion {
            case .karaoke:
                w.isLit = i <= index
                if i == index, forward, !calm { w.pop(from: 1, peak: 1.06, 0.28) }
            case .pop:
                let hidden = w.alphaValue == 0
                w.alphaValue = i <= index ? 1 : 0
                w.isLit = i == index
                if i <= index, hidden, !calm { w.pop(from: 0.55, 0.26) }
            default: break
            }
        }
    }

    func enter() {
        guard !calm, style.motion != .none, let layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0; fade.duration = 0.22
        layer.add(fade, forKey: "in")
        if style.motion != .fade {
            let rise = CABasicAnimation(keyPath: "transform.translation.y")
            rise.fromValue = -(style.motion == .slide ? frame.height * 0.7 : 10); rise.duration = 0.26
            rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(rise, forKey: "rise")
        }
    }

    func leave(atOnce: Bool = false) {
        guard !atOnce, !calm, style.motion != .none, let layer else { return removeFromSuperview() }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in MainActor.assumeIsolated { self?.removeFromSuperview() } }
        layer.opacity = 0
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1; a.toValue = 0; a.duration = 0.16
        layer.add(a, forKey: "out")
        CATransaction.commit()
    }
}

/// The strip across the display that holds the line.
final class StripView: NSView {
    private(set) var line: LineView?
    private(set) var sub: LineView?
    var onDrag: ((NSPoint) -> Void)?
    private var grab: NSPoint?
    var isMoving = false { didSet { needsDisplay = true } }
    let backdrop = BackdropView(frame: .zero)
    /// The look of the panel, and the room under the line for a translation. Set before `show`.
    var panel = CaptionStyle(), subRoom = 0.0
    /// Everything that is on screen: the panel, or only the words.
    let island = IslandView(frame: .zero)
    var area: NSRect? { !island.isHidden ? island.frame.intersection(bounds) : line.map { l in panel.hasPanel ? backdrop.frame : l.frame.union(sub?.frame ?? l.frame) } }

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; backdrop.alphaValue = 0; addSubview(backdrop); addSubview(island) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ new: LineView?, x: Double, atOnce: Bool = false) {
        line?.leave(atOnce: atOnce)
        line = new
        translate(nil, x: x, atOnce: atOnce)
        guard let new else { return placePanel(atOnce: atOnce) }
        put(new, x: x)
        placePanel(atOnce: atOnce)
        addSubview(new)
        new.enter()
    }
    /// The translation, under the lyric line.
    func translate(_ new: LineView?, x: Double, atOnce: Bool = false) {
        sub?.leave(atOnce: atOnce)
        sub = new
        guard let new, let line else { return placePanel(atOnce: atOnce) }
        new.setFrameOrigin(NSPoint(x: left(new.frame.width, x), y: (line.frame.minY - new.frame.height + 6).rounded()))
        placePanel(atOnce: atOnce)
        addSubview(new)
        new.enter()
        needsDisplay = true
    }
    func put(_ l: LineView, x: Double) {
        l.setFrameOrigin(NSPoint(x: left(l.frame.width, x), y: ((bounds.height - l.frame.height) / 2).rounded()))
        needsDisplay = true
    }
    private var fixedWidth: Double? { panel.hasPanel && panel.panelWidth > 0 ? min((bounds.width * panel.panelWidth).rounded(), bounds.width - 16) : nil }
    /// The left edge that keeps a line, and the panel around it, on the display.
    private func left(_ width: Double, _ x: Double) -> Double {
        let whole = fixedWidth ?? width + (panel.hasPanel ? panel.border * 2 : 0)
        return (edge(whole, x) + (whole - width) / 2).rounded(.down)
    }
    private func edge(_ whole: Double, _ x: Double) -> Double { min(max(bounds.width * x - whole / 2, 8), max(8, bounds.width - whole - 8)).rounded() }
    private func placePanel(atOnce: Bool) {
        let on = panel.hasPanel && line != nil
        if on, let line {
            var r = line.frame
            if let sub { r = r.union(sub.frame) }
            if let w = fixedWidth {
                // Always the same size, so a picture stays still from line to line.
                let h = max(line.frame.height, LineView.height(panel))
                r = r.union(NSRect(x: r.minX, y: bounds.midY - h / 2 - subRoom, width: 1, height: h + subRoom).insetBy(dx: 0, dy: -1).integral)
                r.origin.x = edge(w, panel.x) + panel.border; r.size.width = w - panel.border * 2
            }
            backdrop.style = panel
            backdrop.frame = r.integral.insetBy(dx: -panel.border, dy: -panel.border)
        }
        let alpha = on ? 1.0 : 0
        guard backdrop.alphaValue != alpha || atOnce else { return }
        if atOnce || panel.motion == .none { backdrop.alphaValue = alpha }
        else { NSAnimationContext.runAnimationGroup { $0.duration = 0.2; backdrop.animator().alphaValue = alpha } }
    }

    override func draw(_ dirty: NSRect) {
        guard isMoving, let line else { return }
        let p = NSBezierPath(roundedRect: (area ?? line.frame).insetBy(dx: -4, dy: -4), xRadius: 12, yRadius: 12)
        NSColor.black.withAlphaComponent(0.35).setFill(); p.fill()
        NSColor.controlAccentColor.setStroke(); p.lineWidth = 2; p.stroke()
    }
    override func hitTest(_ point: NSPoint) -> NSView? { isMoving && area?.contains(point) == true ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        guard let line else { return }
        grab = NSPoint(x: e.locationInWindow.x - line.frame.midX, y: e.locationInWindow.y - line.frame.midY)
    }
    override func mouseDragged(with e: NSEvent) {
        guard let grab, let window else { return }
        let p = window.convertPoint(toScreen: e.locationInWindow)
        onDrag?(NSPoint(x: p.x - grab.x, y: p.y - grab.y))
    }
    override func mouseUp(with e: NSEvent) { grab = nil }
}
