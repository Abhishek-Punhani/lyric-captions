import AppKit

struct Song: Equatable { var title: String, artist: String, duration: Double }

/// The camera notch of a display. Displays without one get an island that hangs from the top edge.
struct Notch: Equatable {
    var width: Double, height: Double
    var isReal: Bool { width > 0 }

    @MainActor static func of(_ s: NSScreen) -> Notch {
        guard s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea else { return Notch(width: 0, height: 30) }
        return Notch(width: s.frame.width - l.width - r.width, height: s.safeAreaInsets.top)
    }
}

/// Four bars that move while music plays. They are decoration: the app never hears the sound.
final class BarsView: NSView {
    private let bars = (0..<4).map { _ in CALayer() }
    var color = NSColor.white { didSet { bars.forEach { $0.backgroundColor = color.cgColor } } }
    private(set) var isMoving = false

    override init(frame: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 18, height: 14))
        wantsLayer = true
        for (i, b) in bars.enumerated() {
            b.frame = CGRect(x: Double(i) * 5, y: 0, width: 3, height: 14); b.cornerRadius = 1.5; b.backgroundColor = color.cgColor
            b.transform = Self.tall(0.25)
            layer?.addSublayer(b)
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    private static func tall(_ s: Double) -> CATransform3D { CATransform3DMakeScale(1, s, 1) }

    func move(_ on: Bool) {
        guard on != isMoving else { return }
        isMoving = on
        for (i, b) in bars.enumerated() {
            guard on else { b.removeAnimation(forKey: "music"); continue }
            let a = CAKeyframeAnimation(keyPath: "transform")
            a.values = [[0.3, 0.9, 0.45, 1, 0.3], [0.8, 0.35, 1, 0.5, 0.8], [0.45, 1, 0.3, 0.75, 0.45], [0.7, 0.4, 0.85, 0.3, 0.7]][i].map { NSValue(caTransform3D: Self.tall($0)) }
            a.duration = [1.1, 0.9, 1.25, 1.0][i]; a.repeatCount = .infinity
            a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
            b.add(a, forKey: "music")
        }
    }
}

/// The black shape around the notch: moving bars, song, time, and the lyrics in small letters.
final class IslandView: NSView {
    private(set) var line: LineView?
    private(set) var sub: LineView?
    let bars = BarsView(frame: .zero)
    let title = NSTextField(labelWithString: ""), time = NSTextField(labelWithString: "")
    private var clock: Timer?, shrink: Timer?
    private var notch = Notch(width: 0, height: 30), style = CaptionStyle(), roomForSub = false, center = 0.0
    /// The song and the second it has reached.
    var playing: () -> (song: Song, second: Double)? = { nil }

    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = 18; layer?.masksToBounds = true
        layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        for f in [title, time] { f.textColor = .white.withAlphaComponent(0.85); f.lineBreakMode = .byTruncatingTail; f.cell?.usesSingleLineMode = true }
        title.font = .systemFont(ofSize: 11, weight: .semibold); title.alignment = .center
        time.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium); time.alignment = .right
        [bars, title, time].forEach(addSubview)
        isHidden = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Hour-long recordings show only the time reached: both numbers would run under the notch.
    static func clockText(_ second: Double, of duration: Double) -> String {
        func t(_ v: Double) -> String {
            let s = Int(max(0, min(v, 86_400)))
            return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
        }
        return duration > 0 && duration < 3600 ? t(min(second, duration)) + " / " + t(duration) : t(second)
    }

    // MARK: Sizes

    /// Extra height above the display's edge, which hides the two upper round corners.
    static let above = 20.0
    static func width(_ s: CaptionStyle, _ n: Notch, screen: Double) -> Double {
        let w = min(screen - 16, max(n.width + 2 * 106, s.islandSize * 28))
        return (w / 2).rounded(.up) * 2
    }
    private func small(_ s: CaptionStyle) -> CaptionStyle { var t = s; t.size = max(9, s.size * s.subSize.clamped(0.6, 0.9)); t.text = s.subText; t.motion = s.motion == .none ? .none : .fade; t.capitals = false; return t }
    static func lyric(_ s: CaptionStyle) -> CaptionStyle { var t = s; t.size = s.islandSize; t.outlineWidth = 0; t.shadow = false; return t }
    private var titleRow: Double { notch.isReal && style.islandTitle ? 20 : 0 }
    private var wordsTop: Double { Self.above + notch.height + titleRow }
    private func height(open: Bool) -> Double {
        let lyric = Self.lyric(style)
        guard open else { return (wordsTop + (notch.isReal ? 6 : 0)).rounded(.up) }
        return (wordsTop + LineView.height(lyric) + (roomForSub ? LineView.height(small(lyric)) - 6 : 0) + 6).rounded(.up)
    }
    static func tallest(_ s: CaptionStyle, _ n: Notch) -> Double { n.height + 20 + (LineView.height(lyric(s)) * 2 + 20).rounded(.up) }

    // MARK: Content

    /// `inside` is the strip along the top edge of the display.
    func show(_ c: Caption?, style s: CaptionStyle, notch n: Notch, hasMeanings: Bool, inside: NSRect, moving: Bool, calm: Bool, animated: Bool) {
        let fresh = isHidden
        style = s; notch = n; roomForSub = hasMeanings; center = inside.midX
        isHidden = false
        shrink?.invalidate()
        line?.leave(atOnce: !animated); sub?.leave(atOnce: !animated); line = nil; sub = nil
        let w = Self.width(s, n, screen: inside.width)
        if let c {
            let l = LineView(c, style: Self.lyric(s), maxWidth: w - 48, calm: calm)
            l.setFrameOrigin(NSPoint(x: ((w - l.frame.width) / 2).rounded(), y: wordsTop))
            addSubview(l); l.enter(); line = l
            resize(w, open: true, inside, animated: animated && !fresh && !calm)
        } else if animated, !fresh, frame.height > height(open: false) + 1 {
            // A short gap between two lines must not make the island jump.
            shrink = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { guard let self else { return }; self.resize(w, open: false, inside, animated: !calm) } }
        } else { resize(w, open: false, inside, animated: false) }
        bars.color = NSColor(hex: s.highlight)
        title.isHidden = !s.islandTitle
        placeTop(w)
        run(moving, calm: calm)
    }
    func translate(_ text: String?, calm: Bool) {
        sub?.leave(atOnce: calm); sub = nil
        guard let text, let line else { return }
        let s = small(Self.lyric(style)), room = Self.width(style, notch, screen: Double(superview?.bounds.width ?? 1440)) - 48
        let v = LineView.oneRow(text, style: s, maxWidth: room, calm: calm)
        v.setFrameOrigin(NSPoint(x: ((room + 48 - v.frame.width) / 2).rounded(), y: line.frame.maxY - 6))
        addSubview(v); v.enter(); sub = v
    }
    /// Under the pointer the island turns see-through, so it never hides what the user wants to read.
    static let faint = 0.12
    private(set) var isFaint = false
    func fade(_ on: Bool) {
        guard on != isFaint else { return }
        isFaint = on
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = on ? Self.faint : 1 }
    }
    func hide() {
        guard !isHidden else { return }
        fade(false); isHidden = true; line?.removeFromSuperview(); sub?.removeFromSuperview(); line = nil; sub = nil
        shrink?.invalidate(); run(false, calm: true)
    }
    /// The bars and the time stand still while the music does.
    func run(_ on: Bool, calm: Bool) {
        bars.move(on && !calm)
        clock?.invalidate(); clock = nil
        tick()
        guard on else { return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.1; RunLoop.main.add(t, forMode: .common); clock = t
    }
    private func tick() {
        guard let p = playing() else { return }
        let now = Self.clockText(p.second, of: p.song.duration), name = [p.song.title, p.song.artist].filter { !$0.isEmpty }.joined(separator: " · ")
        if time.stringValue != now { time.stringValue = now }
        if title.stringValue != name { title.stringValue = name }
    }
    private func placeTop(_ w: Double) {
        let mid = Self.above + notch.height / 2
        bars.setFrameOrigin(NSPoint(x: 16, y: (mid - 7).rounded()))
        time.frame = NSRect(x: w - 14 - 84, y: (mid - 7).rounded(), width: 84, height: 14)
        title.frame = notch.isReal ? NSRect(x: 16, y: Self.above + notch.height + 3, width: w - 32, height: 14) : NSRect(x: 100, y: (mid - 7).rounded(), width: w - 200, height: 14)
    }
    private func resize(_ w: Double, open: Bool, _ inside: NSRect, animated: Bool) {
        let h = height(open: open), to = NSRect(x: (center - w / 2).rounded(), y: inside.maxY - h + Self.above, width: w, height: h)
        guard to != frame else { return }
        if animated { NSAnimationContext.runAnimationGroup { $0.duration = 0.25; $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); animator().frame = to } } else { frame = to }
    }
}

extension Double { func clamped(_ a: Double, _ b: Double) -> Double { Swift.min(Swift.max(self, a), b) } }
