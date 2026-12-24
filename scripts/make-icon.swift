// Draws the app icon and writes an .icns file: swift scripts/make-icon.swift <output.icns>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appendingPathComponent("LyricCaptions-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 186 * s, yRadius: 186 * s)
    NSGradient(starting: NSColor(red: 0.10, green: 0.13, blue: 0.24, alpha: 1), ending: NSColor(red: 0.18, green: 0.33, blue: 0.47, alpha: 1))!.draw(in: tile, angle: 90)
    // Three lines of a verse; the middle one is being sung.
    for (y, width, alpha) in [(652.0, 380.0, 0.35), (474.0, 560.0, 1.0), (296.0, 300.0, 0.35)] {
        (alpha == 1 ? NSColor(red: 1, green: 0.80, blue: 0.42, alpha: 1) : NSColor(white: 1, alpha: alpha)).setFill()
        NSBezierPath(roundedRect: NSRect(x: 232 * s, y: y * s, width: width * s, height: 76 * s), xRadius: 38 * s, yRadius: 38 * s).fill()
    }
    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", "-o", out.path, set.path]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
