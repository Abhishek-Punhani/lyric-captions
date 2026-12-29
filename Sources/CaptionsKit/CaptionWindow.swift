import AppKit
import SwiftUI

/// Transparent, above every app and full-screen space, and never takes the keyboard.
class FloatingPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar // After isFloatingPanel, which resets the level.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// AppKit would otherwise push a window away from the menu bar.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

@MainActor
final class CaptionWindow {
    let panel = FloatingPanel()
    let strip = StripView(frame: .zero)
    private let settings: CaptionSettings
    private var caption: Caption?
    private var word = 0
    private var meaning: String?
    /// Leaves room under the line, so the line does not jump when a translation arrives.
    var hasMeanings = false { didSet { if hasMeanings != oldValue { rebuild() } } }
    private var buttons: FloatingPanel?
    private var monitors: [Any] = []
    private var hideButtons: Timer?
    private var hidePaused: Timer?
    /// How visible the line is, or is becoming.
    private(set) var opacity = 1.0 { didSet { panel.animator().alphaValue = opacity } }
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
    private var pausedAt = -Double.infinity
    var isPlaying = false { didSet { if isPlaying != oldValue { pausedAt = now(); dim(); if !strip.island.isHidden { strip.island.run(isPlaying, calm: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }; buttonState.playing = isPlaying } } }
    let buttonState = ButtonState()
    var onPress: ((PlayerButton) -> Void)? { didSet { buttonState.press = onPress } }

    /// Shown while the user is choosing a look or a place and no song line is on screen.
    static let sample = Caption(id: -1, words: "This is how your lyrics will look".split(separator: " ").map(String.init))
    var isPreviewing = false { didSet { if isPreviewing != oldValue { rebuild() } } }
    var isMoving = false {
        didSet {
            guard isMoving != oldValue else { return }
            strip.isMoving = isMoving
            panel.ignoresMouseEvents = !isMoving
            rebuild()
        }
    }

    init(settings: CaptionSettings) {
        self.settings = settings
        panel.contentView = strip
        panel.ignoresMouseEvents = true
        panel.setAccessibilityLabel("Lyrics")
        strip.onDrag = { [weak self] in self?.drag(to: $0) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
    }

    var screen: NSScreen? {
        NSScreen.screens.first { $0.captionID == settings.style.display }
            ?? (settings.style.island ? NSScreen.screens.first { $0.safeAreaInsets.top > 0 } : nil) ?? NSScreen.screens.first
    }
    /// The song, for the island. It shows even when there are no lyrics.
    var song: Song? { didSet { if song != oldValue, settings.style.island { rebuild() } } }
    var second: () -> Double = { 0 }
    /// Tests can ask for another notch than this Mac has.
    var notch: @MainActor (NSScreen) -> Notch = { Notch.of($0) }
    private var visible: Caption? { isMoving || isPreviewing ? caption ?? Self.sample : settings.captionsOn ? caption : nil }

    func show(_ c: Caption?, meaning m: String? = nil) { caption = c; meaning = m; word = 0; present(visible) }
    /// The translation of the line on screen has arrived.
    func explain(_ m: String?) {
        guard m != meaning else { return }
        meaning = m
        if strip.line != nil || strip.island.line != nil { addMeaning(animated: true) }
    }
    private var subStyle: CaptionStyle {
        var s = settings.style.checked
        s.size = max(12, s.size * s.subSize); s.outlineWidth *= max(0.6, s.subSize); s.text = s.subText
        s.motion = s.motion == .none ? .none : .fade; s.capitals = false
        return s
    }
    /// The longest a line may be: inside the panel, or almost the whole display.
    private func room(_ s: CaptionStyle, _ screen: NSScreen) -> Double {
        guard s.hasPanel else { return screen.frame.width * 0.94 - 36 }
        return (s.panelWidth > 0 ? min((screen.frame.width * s.panelWidth).rounded(), screen.frame.width - 16) : screen.frame.width * 0.94) - 36 - s.border * 2
    }
    private func addMeaning(animated: Bool) {
        let text = caption == nil && hasMeanings ? "This is where the translation goes" : meaning
        if settings.style.island { return strip.island.translate(hasMeanings ? text : nil, calm: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !animated) }
        guard hasMeanings, let text, let screen else { return strip.translate(nil, x: 0) }
        let s = subStyle, room = room(s, screen)
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !animated
        let view = LineView.oneRow(text, style: s, maxWidth: room, calm: calm)
        strip.translate(view, x: s.x)
    }
    func sing(_ i: Int) { word = i; (strip.line ?? strip.island.line)?.sing(i) }
    /// After a change of look, place or display.
    func rebuild() { present(visible, animated: false) }

    private func present(_ c: Caption?, animated: Bool = true) {
        if settings.style.island { return presentIsland(c, animated: animated) }
        strip.island.hide()
        guard let c, let screen else { strip.show(nil, x: 0); if !isOnButtons { watchMouse(false) }; return }
        let s = settings.style.checked
        var below = hasMeanings ? s.size * (0.8 + s.subSize * 1.5) + 14 : 0
        // Near the bottom edge the pair moves up, so the translation is never cut off.
        var middle = max(screen.frame.height * s.y, below + 4)
        strip.panel = s; strip.subRoom = hasMeanings ? LineView.height(subStyle) - 6 : 0
        let half = (max(LineView.height(s), s.size * 1.7) / 2 + s.border + 6).rounded(.up)
        if s.hasPanel { // The whole panel stays on the display.
            below = max(below, half + strip.subRoom)
            middle = max(min(middle, screen.frame.height - half), half + strip.subRoom)
        }
        let height = max(s.size * 2.6 + 40, half * 2 + 8, s.hasPanel ? 0 : LineView.height(s) + 16).rounded() + (below * 2).rounded()
        panel.setFrame(NSRect(x: screen.frame.minX, y: (screen.frame.minY + middle - height / 2).rounded(), width: screen.frame.width, height: height), display: false)
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let line = LineView(c, style: s, maxWidth: room(s, screen), calm: calm || !animated)
        strip.show(line, x: s.x, atOnce: !animated)
        line.sing(c == Self.sample ? 3 : word)
        addMeaning(animated: animated)
        panel.orderFrontRegardless()
        watchMouse(settings.hoverButtons && !isMoving)
        dim()
    }

    private func presentIsland(_ c: Caption?, animated: Bool) {
        if strip.line != nil { strip.show(nil, x: 0, atOnce: true) }
        let playing = song ?? (isPreviewing ? Song(title: "Song name", artist: "Artist", duration: 215) : nil)
        guard let playing, let screen, settings.captionsOn || isPreviewing else { strip.island.hide(); watchMouse(false); return }
        let s = settings.style.checked, n = notch(screen), h = IslandView.tallest(s, n)
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        strip.island.playing = { [weak self] in (playing, self?.song == nil ? 83 : self?.second() ?? 0) }
        strip.island.show(c, style: s, notch: n, hasMeanings: hasMeanings, inside: strip.bounds, moving: isPlaying, calm: calm, animated: animated)
        strip.island.line?.sing(c == Self.sample ? 3 : word)
        addMeaning(animated: animated)
        panel.orderFrontRegardless()
        watchMouse(true)
        dim()
    }

    /// A paused line fades, then goes away, so it does not sit over other work. The wait counts from
    /// the pause, so drawing the line again (when Chrome reconnects, say) cannot bring it back.
    private func dim() {
        hidePaused?.invalidate()
        guard !isPlaying && !isMoving && !isPreviewing else { opacity = 1; return }
        let left = 10 - (now() - pausedAt)
        guard left > 0 else { opacity = 0; return }
        opacity = settings.style.island ? 1 : 0.45 // A see-through island would show the notch.
        hidePaused = Timer.scheduledTimer(withTimeInterval: left, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.opacity = 0 } }
    }

    private func drag(to centre: NSPoint) {
        guard let target = NSScreen.screens.first(where: { $0.frame.contains(centre) }) ?? screen else { return }
        var s = settings.style
        s.display = target.captionID
        s.x = (centre.x - target.frame.minX) / target.frame.width
        s.y = (centre.y - target.frame.minY) / target.frame.height
        settings.style = s.checked // Saving calls back into rebuild().
    }

    // MARK: Buttons that appear under the pointer

    private var lineOnScreen: NSRect? { strip.area.map { panel.convertToScreen($0) } }

    private func watchMouse(_ on: Bool) {
        if !on { monitors.forEach(NSEvent.removeMonitor); monitors = []; buttons?.orderOut(nil); strip.island.fade(false); return }
        if !wantsButtons { buttons?.orderOut(nil) }
        guard monitors.isEmpty else { return }
        // Mouse movement needs no permission, unlike keys. Only the pointer's place is looked at.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved(NSEvent.mouseLocation) } }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] e in MainActor.assumeIsolated { self?.pointerMoved(NSEvent.mouseLocation) }; return e }) { monitors.append(m) }
    }

    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    /// The buttons stay under the pointer while the next song loads, so they can be pressed again.
    private var isOnButtons: Bool { buttons.map { $0.isVisible && $0.frame.contains(pointer()) } ?? false }

    private var wantsButtons: Bool { settings.style.island ? settings.islandButtons : settings.hoverButtons }

    func pointerMoved(_ p: NSPoint) {
        strip.island.fade(!strip.island.isHidden && panel.alphaValue > 0 && lineOnScreen?.contains(p) == true)
        guard panel.alphaValue > 0 || buttons?.isVisible == true else { return }
        let line = lineOnScreen, over = line?.contains(p) == true || (buttons?.isVisible == true && buttons!.frame.insetBy(dx: -12, dy: -12).contains(p))
        if over { hideButtons?.invalidate(); hideButtons = nil; if let line, wantsButtons { showButtons(near: line) } }
        else if buttons?.isVisible == true, hideButtons == nil {
            hideButtons = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.buttons?.orderOut(nil); self?.hideButtons = nil }
            }
        }
    }

    private func showButtons(near line: NSRect) {
        if buttons == nil {
            let b = FloatingPanel(), host = FirstClickView(rootView: PlayerButtons(state: buttonState))
            b.contentView = host
            b.setContentSize(host.fittingSize)
            buttons = b
        }
        guard let b = buttons, !b.isVisible, let screen else { return }
        let above = line.maxY + 6 + b.frame.height < screen.visibleFrame.maxY
        b.setFrameOrigin(NSPoint(x: (line.midX - b.frame.width / 2).rounded(), y: (above ? line.maxY + 4 : line.minY - b.frame.height - 4).rounded()))
        b.orderFrontRegardless()
    }
    var buttonsPanel: FloatingPanel? { buttons }
}

/// Lets a button work on the first click while another app is in front.
final class FirstClickView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class ButtonState: ObservableObject {
    @Published var playing = false
    var press: ((PlayerButton) -> Void)?
}

struct PlayerButtons: View {
    @ObservedObject var state: ButtonState
    var body: some View {
        HStack(spacing: 4) {
            button("backward.fill", "Previous song", .previous)
            button(state.playing ? "pause.fill" : "play.fill", state.playing ? "Pause" : "Play", .playpause)
            button("forward.fill", "Next song", .next)
        }
        .padding(6)
        .background(.black.opacity(0.72), in: Capsule())
        .fixedSize()
    }
    private func button(_ icon: String, _ label: String, _ b: PlayerButton) -> some View {
        Button { state.press?(b) } label: {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(width: 36, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

extension NSScreen {
    /// Stable across restarts, unlike the display number.
    var captionID: String {
        guard let n = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let id = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue() else { return localizedName }
        return CFUUIDCreateString(nil, id) as String
    }
}
