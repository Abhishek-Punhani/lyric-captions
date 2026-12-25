import AppKit
import SwiftUI
import Carbon.HIToolbox

public struct KeyCombo: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    /// Carbon modifier bits.
    public var modifiers: UInt32

    /// Control-Option-M. Control-Option-Space is taken by input-source switching on many Macs.
    public static let standard = KeyCombo(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(controlKey | optionKey))

    public init(keyCode: UInt32, modifiers: UInt32) { self.keyCode = keyCode; self.modifiers = modifiers }

    /// Refuses combinations that would swallow normal typing in every app.
    public init?(event: NSEvent) {
        let f = event.modifierFlags
        guard f.contains(.command) || f.contains(.control) || f.contains(.option) else { return nil }
        guard f.contains(.command) || f.contains(.control) else { return nil } // Option alone types characters.
        var m = 0
        if f.contains(.command) { m |= cmdKey }
        if f.contains(.control) { m |= controlKey }
        if f.contains(.option) { m |= optionKey }
        if f.contains(.shift) { m |= shiftKey }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(m))
    }

    public var label: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.keyName(keyCode)
    }

    private static func keyName(_ code: UInt32) -> String {
        let named: [Int: String] = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Delete: "⌫",
                                    kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        if let n = named[Int(code)] { return n }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "Key \(code)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { p in
            UCKeyTranslate(p.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(code), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "Key \(code)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

/// One system-wide hot key (an app may hold several) through Carbon's RegisterEventHotKey. It needs no Accessibility or
/// Input Monitoring permission, because the app is told only about this one combination.
@MainActor
public final class HotKey {
    public var onPress: (() -> Void)?
    public var onRelease: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static var count: UInt32 = 0
    private let number: UInt32

    public init() { Self.count += 1; number = Self.count }

    /// False when another app already owns the combination.
    public func register(_ combo: KeyCombo) -> Bool {
        installHandler()
        unregister()
        return RegisterEventHotKey(combo.keyCode, combo.modifiers, eventID, GetEventDispatcherTarget(), 0, &ref) == noErr
    }

    var eventID: EventHotKeyID { EventHotKeyID(signature: 0x4355_454C, id: number) } // "CUEL"

    public func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var kinds = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let kind = GetEventKind(event)
            let key = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            var id = EventHotKeyID()
            let known = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                          MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr
            return MainActor.assumeIsolated { // Carbon delivers hot keys on the main thread.
                // Every hot key hears about all of them, so pass on the ones that are not ours.
                if known, id.id != key.number { return OSStatus(eventNotHandledErr) }
                if kind == UInt32(kEventHotKeyPressed) { key.onPress?() } else { key.onRelease?() }
                return noErr
            }
        }, kinds.count, &kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}

/// A button that records the next key combination.
public struct HotKeyRecorder: NSViewRepresentable {
    @Binding var combo: KeyCombo
    let label: String
    public init(combo: Binding<KeyCombo>, label: String = "Search shortcut") { _combo = combo; self.label = label }

    public func makeNSView(context: Context) -> RecorderButton {
        let b = RecorderButton()
        b.setAccessibilityLabel(label)
        b.onRecord = { combo = $0 }
        return b
    }
    public func updateNSView(_ b: RecorderButton, context: Context) { b.combo = combo }

    public final class RecorderButton: NSButton {
        var onRecord: ((KeyCombo) -> Void)?
        var combo = KeyCombo.standard { didSet { redraw() } }
        private var recording = false { didSet { redraw() } }

        init() {
            super.init(frame: .zero)
            bezelStyle = .rounded
            target = self
            action = #selector(begin)
            redraw()
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        private func redraw() { title = recording ? "Press keys…" : combo.label }
        @objc private func begin() { recording = true; window?.makeFirstResponder(self) }
        public override var acceptsFirstResponder: Bool { true }
        public override func resignFirstResponder() -> Bool { recording = false; return super.resignFirstResponder() }
        public override func keyDown(with event: NSEvent) { if !take(event) { super.keyDown(with: event) } }
        public override func performKeyEquivalent(with event: NSEvent) -> Bool { take(event) || super.performKeyEquivalent(with: event) }

        private func take(_ event: NSEvent) -> Bool {
            guard recording, event.type == .keyDown else { return false }
            if event.keyCode == 53 { recording = false; return true }
            guard let new = KeyCombo(event: event) else { NSSound.beep(); return true }
            recording = false
            onRecord?(new)
            return true
        }
    }
}
