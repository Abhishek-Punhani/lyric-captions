import AppKit
import KeyShortcuts
import SwiftUI
import UniformTypeIdentifiers

struct CaptionSettingsView: View {
    @ObservedObject var settings: CaptionSettings
    @ObservedObject var info: AppInfo
    var height = 640.0
    private var added: [String] { info.fonts }
    private let fonts = NSFontManager.shared.availableFontFamilies

    var body: some View {
        Form {
            Section("Status") {
                Label(info.text, systemImage: info.good ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(info.good ? .green : .orange)
            }
            Section("Look") {
                Picker("Animation", selection: $settings.style.motion) { ForEach(CaptionMotion.allCases) { Text($0.name).tag($0) } }
                Picker("Font", selection: $settings.style.font) {
                    Text("System").tag("")
                    if !added.isEmpty { Section("Your fonts") { ForEach(added, id: \.self) { Text($0).tag($0) } } }
                    Section("On this Mac") { ForEach(fonts.filter { !added.contains($0) }, id: \.self) { Text($0).tag($0) } }
                }
                HStack {
                    Spacer()
                    if added.contains(settings.style.font) {
                        Button("Remove This Font") { let f = settings.style.font; settings.style.font = ""; Extras.shared.removeFont(f); info.fonts = Extras.shared.fonts.keys.sorted() }
                    }
                    Button("Add Font…", action: addFont)
                }
                if !settings.style.island { slider("Size", $settings.style.size, 16...120, "\(Int(settings.style.size))") }
                Toggle("Bold", isOn: $settings.style.bold)
                Toggle("CAPITALS", isOn: $settings.style.capitals)
                ColorPicker("Text colour", selection: color(\.text), supportsOpacity: false)
                ColorPicker("Highlight colour", selection: color(\.highlight), supportsOpacity: false)
                ColorPicker("Outline colour", selection: color(\.outline), supportsOpacity: false)
                slider("Outline", $settings.style.outlineWidth, 0...10, String(format: "%.1f", settings.style.outlineWidth))
                Toggle("Shadow", isOn: $settings.style.shadow)
            }
            if !settings.style.island { Section("Background and border") {
                Picker("Background", selection: background) { ForEach(Background.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                if background.wrappedValue == .colour {
                    ColorPicker("Background colour", selection: color(\.boxColor), supportsOpacity: false)
                    slider("Strength", $settings.style.box, 0.05...1, "\(Int((settings.style.box * 100).rounded()))%")
                }
                if background.wrappedValue == .picture {
                    if let picture = Extras.shared.picture(settings.style.image) { CropView(picture: picture, style: $settings.style, panel: panelSize(), info: info) }
                    HStack { Spacer(); Button("Choose Another Picture…", action: addPicture) }
                    slider("Strength", $settings.style.imageOpacity, 0.05...1, "\(Int((settings.style.imageOpacity * 100).rounded()))%")
                }
                slider("Border", whole(\.border), 0...20, settings.style.border == 0 ? "None" : "\(Int(settings.style.border)) px")
                if settings.style.border > 0 { ColorPicker("Border colour", selection: color(\.borderColor), supportsOpacity: false) }
                if settings.style.hasPanel {
                    slider("Round corners", whole(\.corner), 0...60, "\(Int(settings.style.corner)) px")
                    if settings.style.image.isEmpty { Toggle("Same width for every line", isOn: Binding { settings.style.panelWidth > 0 } set: { settings.style.panelWidth = $0 ? 0.6 : 0 }) }
                    if settings.style.panelWidth > 0 { slider("Width", $settings.style.panelWidth, 0.2...1, "\(Int((settings.style.panelWidth * 100).rounded()))%") }
                }
            }
            }
            Section("Language") {
                Toggle("Write lyrics in English letters", isOn: $settings.englishLetters)
                Toggle("Show the English translation", isOn: $settings.translate)
                if settings.translate {
                    if !info.translation.isEmpty { Text(info.translation).foregroundStyle(.secondary) }
                    slider("Translation size", $settings.style.subSize, 0.3...1, "\(Int((settings.style.subSize * 100).rounded()))%")
                    ColorPicker("Translation colour", selection: color(\.subText), supportsOpacity: false)
                }
                Text("Translation happens on this Mac and can be wrong, above all for poetry.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Keyboard shortcuts") {
                Toggle("Use shortcuts in every app", isOn: $settings.keysOn)
                if settings.keysOn {
                    ForEach(KeyAction.allCases) { a in
                        LabeledContent(a.name) {
                            if info.taken.contains(a) { Text("Used by another app").font(.caption).foregroundStyle(.orange) }
                            HotKeyRecorder(combo: Binding { settings.keys[a] ?? a.standard } set: { settings.keys[a] = $0 }, label: a.name).frame(width: 130, height: 24)
                        }
                    }
                    Text("Click a shortcut, then press the new keys.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Position") {
                Picker("Show lyrics", selection: $settings.style.island) { Text("As a floating line").tag(false); Text("In an island at the top").tag(true) }
                if settings.style.island {
                    slider("Letter size", whole(\.islandSize), 11...28, "\(Int(settings.style.islandSize))")
                    Toggle("Song title", isOn: $settings.style.islandTitle)
                    Toggle("Previous, pause and next buttons", isOn: $settings.islandButtons)
                    Text("Point at the island and it turns see-through; the buttons appear below it. Clicks go to the window behind.").font(.caption).foregroundStyle(.secondary)
                    Text("Wraps around the notch, with the song and its time. On a display without a notch it hangs from the top edge. The bars move while music plays, but do not follow its sound.").font(.caption).foregroundStyle(.secondary)
                } else {
                HStack {
                    Button("Bottom") { place(0.1) }
                    Button("Middle") { place(0.5) }
                    Button("Top") { place(0.9) }
                    Spacer()
                    Text("or choose Move Captions in the menu and drag").foregroundStyle(.secondary).font(.caption)
                }
                slider("Up and down", $settings.style.y, 0.02...0.98, "\(Int(settings.style.y * 100))%")
                slider("Left and right", $settings.style.x, 0...1, "\(Int(settings.style.x * 100))%")
                }
                if NSScreen.screens.count > 1 {
                    Picker("Display", selection: $settings.style.display) {
                        Text("Main display").tag("")
                        ForEach(NSScreen.screens, id: \.captionID) { Text($0.localizedName).tag($0.captionID) }
                    }
                }
            }
            Section("Behaviour") {
                slider("Show lines early", $settings.style.lead, -3...3, String(format: "%+.2f s", settings.style.lead))
                if !settings.style.island { Toggle("Show buttons when the pointer is over the lyrics", isOn: $settings.hoverButtons) }
                Toggle("Look up lyrics on lrclib.net", isOn: $settings.online)
                Text("Sends the title, artist and length of the song that is playing. Nothing else leaves this Mac.").font(.caption).foregroundStyle(.secondary)
                Button("Reset look and position") { settings.style = CaptionStyle() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: height)
        .alert("That did not work", isPresented: Binding { info.problem != nil } set: { if !$0 { info.problem = nil } }) { Button("OK") {} } message: { Text(info.problem ?? "") }
    }

    private enum Background: String, CaseIterable { case none = "None", colour = "Colour", picture = "Picture" }
    private var background: Binding<Background> {
        Binding { !settings.style.image.isEmpty ? .picture : settings.style.box > 0 ? .colour : .none } set: { new in
            switch new {
            case .none: change { $0.image = ""; $0.box = 0 }
            case .colour: change { $0.image = ""; if $0.box == 0 { $0.box = 0.6 } }
            case .picture: DispatchQueue.main.async { addPicture() } // Let the menu close first.
            }
            Extras.shared.removePictures(except: settings.style.image)
        }
    }
    /// Several values at once, so the lyrics are drawn again only once.
    private func change(_ f: (inout CaptionStyle) -> Void) { var s = settings.style; f(&s); settings.style = s }
    private func ask(_ message: String, _ types: [UTType]) -> URL? {
        let p = NSOpenPanel()
        p.message = message; p.allowedContentTypes = types; p.allowsMultipleSelection = false; p.canChooseDirectories = false
        return p.runModal() == .OK ? p.url : nil
    }
    private func addFont() {
        guard let file = ask("Choose a font file (.ttf, .otf or .ttc)", [.font]) else { return }
        do { let f = try Extras.shared.addFont(file); info.fonts = Extras.shared.fonts.keys.sorted(); settings.style.font = f } catch { info.problem = error.localizedDescription }
    }
    private func addPicture() {
        guard let file = ask("Choose a picture for the background", [.image]) else { return }
        do {
            let name = try Extras.shared.addPicture(file)
            change { $0.image = name; $0.imageX = 0.5; $0.imageY = 0.5; if $0.panelWidth == 0 { $0.panelWidth = 0.6 } }
            Extras.shared.removePictures(except: name)
        } catch { info.problem = error.localizedDescription }
    }
    /// The inside of the panel, where the picture goes.
    private func panelSize() -> CGSize {
        let s = settings.style.checked
        let screen = NSScreen.screens.first { $0.captionID == s.display } ?? NSScreen.screens.first
        var sub = s; sub.size = max(12, s.size * s.subSize)
        return CGSize(width: (screen?.frame.width ?? 1440) * s.panelWidth - s.border * 2, height: LineView.height(s) + (settings.translate ? LineView.height(sub) - 6 : 0))
    }
    private func whole(_ k: WritableKeyPath<CaptionStyle, Double>) -> Binding<Double> {
        Binding { settings.style[keyPath: k] } set: { if settings.style[keyPath: k] != $0.rounded() { settings.style[keyPath: k] = $0.rounded() } }
    }

    private func place(_ y: Double) { settings.style.y = y; settings.style.x = 0.5 }
    private func slider(_ name: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ value: String) -> some View {
        LabeledContent(name) { HStack { Slider(value: v, in: r).labelsHidden().accessibilityLabel(name); Text(value).monospacedDigit().frame(width: 58, alignment: .trailing) } }
    }
    private func color(_ k: WritableKeyPath<CaptionStyle, String>) -> Binding<Color> {
        Binding { Color(nsColor: NSColor(hex: settings.style[keyPath: k])) } set: { settings.style[keyPath: k] = NSColor($0).hex }
    }
}

/// The whole picture, with the part that will show marked. Dragging moves that part.
struct CropView: View {
    let picture: CGImage
    @Binding var style: CaptionStyle
    let panel: CGSize
    let info: AppInfo

    var body: some View {
        let image = CGSize(width: picture.width, height: picture.height), k = min(400 / image.width, 190 / image.height)
        let part = PanelMath.crop(image: image, box: panel, x: style.imageX, y: style.imageY)
        let r = CGRect(x: part.minX * k, y: part.minY * k, width: part.width * k, height: part.height * k)
        VStack(spacing: 6) {
            Image(decorative: picture, scale: 1).resizable().frame(width: image.width * k, height: image.height * k)
                .overlay { Path { $0.addRect(CGRect(x: 0, y: 0, width: image.width * k, height: image.height * k)); $0.addRect(r) }.fill(.black.opacity(0.6), style: FillStyle(eoFill: true)) }
                .overlay { Path(r.insetBy(dx: 1, dy: 1)).stroke(.white, lineWidth: 2) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    let start = info.dragFrom ?? CGPoint(x: style.imageX, y: style.imageY)
                    info.dragFrom = start
                    let spareX = (image.width - part.width) * k, spareY = (image.height - part.height) * k
                    var s = style
                    if spareX > 1 { s.imageX = min(max(start.x + g.translation.width / spareX, 0), 1) }
                    if spareY > 1 { s.imageY = min(max(start.y + g.translation.height / spareY, 0), 1) }
                    style = s
                }.onEnded { _ in info.dragFrom = nil })
                .accessibilityLabel("Picture. The marked part is shown behind the lyrics.")
            Text("The marked part is shown; the rest is cut off. Drag to move it.").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

@MainActor
final class AppInfo: ObservableObject { @Published var text = ""; @Published var good = false; @Published var translation = ""; @Published var taken: Set<KeyAction> = []
    @Published var fonts: [String] = Extras.shared.fonts.keys.sorted(); @Published var problem: String?
    var dragFrom: CGPoint? // Where the picture was when a drag began.
}
