import AppKit
import KeyShortcuts
import SwiftUI

struct CaptionSettingsView: View {
    @ObservedObject var settings: CaptionSettings
    @ObservedObject var info: AppInfo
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
                    ForEach(fonts, id: \.self) { Text($0).tag($0) }
                }
                slider("Size", $settings.style.size, 16...120, "\(Int(settings.style.size))")
                Toggle("Bold", isOn: $settings.style.bold)
                Toggle("CAPITALS", isOn: $settings.style.capitals)
                ColorPicker("Text colour", selection: color(\.text), supportsOpacity: false)
                ColorPicker("Highlight colour", selection: color(\.highlight), supportsOpacity: false)
                ColorPicker("Outline colour", selection: color(\.outline), supportsOpacity: false)
                slider("Outline", $settings.style.outlineWidth, 0...10, String(format: "%.1f", settings.style.outlineWidth))
                Toggle("Shadow", isOn: $settings.style.shadow)
                slider("Background", $settings.style.box, 0...1, settings.style.box == 0 ? "None" : "\(Int(settings.style.box * 100))%")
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
                HStack {
                    Button("Bottom") { place(0.1) }
                    Button("Middle") { place(0.5) }
                    Button("Top") { place(0.9) }
                    Spacer()
                    Text("or choose Move Captions in the menu and drag").foregroundStyle(.secondary).font(.caption)
                }
                slider("Up and down", $settings.style.y, 0.02...0.98, "\(Int(settings.style.y * 100))%")
                slider("Left and right", $settings.style.x, 0...1, "\(Int(settings.style.x * 100))%")
                if NSScreen.screens.count > 1 {
                    Picker("Display", selection: $settings.style.display) {
                        Text("Main display").tag("")
                        ForEach(NSScreen.screens, id: \.captionID) { Text($0.localizedName).tag($0.captionID) }
                    }
                }
            }
            Section("Behaviour") {
                slider("Show lines early", $settings.style.lead, -3...3, String(format: "%+.2f s", settings.style.lead))
                Toggle("Show buttons when the pointer is over the lyrics", isOn: $settings.hoverButtons)
                Toggle("Look up lyrics on lrclib.net", isOn: $settings.online)
                Text("Sends the title, artist and length of the song that is playing. Nothing else leaves this Mac.").font(.caption).foregroundStyle(.secondary)
                Button("Reset look and position") { settings.style = CaptionStyle() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
    }

    private func place(_ y: Double) { settings.style.y = y; settings.style.x = 0.5 }
    private func slider(_ name: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ value: String) -> some View {
        LabeledContent(name) { HStack { Slider(value: v, in: r).labelsHidden().accessibilityLabel(name); Text(value).monospacedDigit().frame(width: 58, alignment: .trailing) } }
    }
    private func color(_ k: WritableKeyPath<CaptionStyle, String>) -> Binding<Color> {
        Binding { Color(nsColor: NSColor(hex: settings.style[keyPath: k])) } set: { settings.style[keyPath: k] = NSColor($0).hex }
    }
}

@MainActor
final class AppInfo: ObservableObject { @Published var text = ""; @Published var good = false; @Published var translation = ""; @Published var taken: Set<KeyAction> = [] }
