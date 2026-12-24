#if DEBUG
import AppKit

/// Test builds only: saves pictures of our own caption strip, so a test can be watched without
/// permission to record the screen. Release builds do not contain this file.
@MainActor
enum FrameTap {
    static var count = 0
    static func start(_ w: CaptionWindow, _ dir: String) {
        let t = Timer(timeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { save(w, dir); press(w, dir) } }
        RunLoop.main.add(t, forMode: .common)
    }
    /// A file named "press" holding 0, 1 or 2 clicks that button of the hover controls.
    private static func press(_ w: CaptionWindow, _ dir: String) {
        let file = "\(dir)/press"
        guard let which = (try? String(contentsOfFile: file, encoding: .utf8)).flatMap({ Int($0) }), let line = w.strip.line else { return }
        try? FileManager.default.removeItem(atPath: file)
        let f = w.panel.convertToScreen(line.frame)
        w.pointerMoved(NSPoint(x: f.midX, y: f.midY))
        guard let b = w.buttonsPanel, b.isVisible else { return }
        click(b, NSPoint(x: 24 + Double(which) * (b.frame.width - 48) / 2, y: b.frame.height / 2))
    }
    static func picture(_ w: CaptionWindow) -> CGImage? {
        guard let layer = w.strip.layer, layer.bounds.width > 1 else { return nil }
        let c = CGContext(data: nil, width: Int(layer.bounds.width), height: Int(layer.bounds.height), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        (layer.presentation() ?? layer).render(in: c)
        return c.makeImage()
    }
    private static func save(_ w: CaptionWindow, _ dir: String) {
        guard let image = picture(w), let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        count += 1
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        try? png.write(to: URL(fileURLWithPath: "\(dir)/c\(ms)_\(Int(w.panel.alphaValue * 100)).png"))
    }
}
#endif
#if DEBUG
/// Sends a mouse click to one of our own windows. The system pointer does not move.
@MainActor func click(_ w: NSWindow, _ p: NSPoint) {
    func event(_ t: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    // A button waits inside mouse-down for the mouse-up, so the mouse-up has to be queued first.
    NSApp.postEvent(event(.leftMouseUp), atStart: false)
    w.sendEvent(event(.leftMouseDown))
    // Nobody waited for it: deliver it normally.
    if let up = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .eventTracking, dequeue: true) { w.sendEvent(up) }
}
#endif
