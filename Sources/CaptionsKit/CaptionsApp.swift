import AppKit
import LyricsCore
import KeyShortcuts
import SwiftUI

@MainActor
public final class CaptionsApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let settings = CaptionSettings()
    private let info = AppInfo()
    private let link = PlayerLink()
    private let store: LyricsStore
    private let resolver: LyricsResolver
    private var engine: CaptionEngine!
    private var window: CaptionWindow!
    private var item: NSStatusItem!
    private var settingsWindow: NSWindow?
    private let ownLyrics: URL
    private let translator = Translator()
    private var lines: [String] = []
    private var current: Int?
    private let hotKeys = Dictionary(uniqueKeysWithValues: KeyAction.allCases.map { ($0, HotKey()) })

    public override init() {
        let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LyricCaptions")
        var own = home.appendingPathComponent("My Lyrics")
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["CAPTIONS_TEST_LYRICS"] { own = URL(fileURLWithPath: test) }
        #endif
        ownLyrics = own
        store = LyricsStore(folder: home.appendingPathComponent("Songs"))
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        resolver = LyricsResolver(store: store, client: LRCLIBClient(transport: SecureTransport(), userAgent: "LyricCaptions/\(version) (personal macOS app)"), preferLatin: true)
        super.init()
    }

    public func applicationDidFinishLaunching(_ n: Notification) {
        Extras.shared.loadFonts(); info.fonts = Extras.shared.fonts.keys.sorted()
        Extras.shared.removePictures(except: settings.style.image)
        window = CaptionWindow(settings: settings)
        engine = CaptionEngine { [weak self] track in
            guard let self else { return .missing }
            return await self.resolver.resolve(track, local: Self.own(track, in: self.ownLyrics), online: self.settings.online)
        }
        engine.lead = settings.style.lead
        engine.onCaption = { [weak self] c in
            guard let self else { return }
            self.current = c?.id
            if let c { self.translator.look(at: c.id) }
            self.window.show(c, meaning: c.flatMap { self.translator.text($0.id) })
        }
        engine.onLines = { [weak self] in self?.lines = $0; self?.translate() }
        translator.onLine = { [weak self] i in if let self, i == self.current { self.window.explain(self.translator.text(i)) } }
        translator.onState = { [weak self] in self?.translationChanged() }
        settings.onTranslate = { [weak self] in self?.translate() }
        settings.onLetters = { [weak self] in self?.spell() }
        settings.onKeys = { [weak self] in self?.registerKeys() }
        spell(); registerKeys()
        engine.onWord = { [weak self] in self?.window.sing($0) }
        engine.onStatus = { [weak self] in self?.update() }
        link.onState = { [weak self] in self?.engine.apply($0) }
        link.onStatus = { [weak self] in self?.update() }
        window.second = { [weak self] in self?.engine.position ?? 0 }
        window.onPress = { [weak self] in self?.link.press($0) }
        settings.onChange = { [weak self] in guard let self else { return }; self.engine.lead = self.settings.style.checked.lead; if self.settings.style.island { self.window.isMoving = false }; self.window.rebuild() }
        settings.onOnline = { [weak self] in self?.engine.search() }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "captions.bubble", accessibilityDescription: "Lyric Captions")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        var port = PlayerLink.port
        #if DEBUG
        if let p = ProcessInfo.processInfo.environment["CAPTIONS_TEST_PORT"].flatMap(UInt16.init) { port = p }
        #endif
        link.start(port: port)
        update()
        #if DEBUG
        if let dir = ProcessInfo.processInfo.environment["CAPTIONS_TEST_FRAMES"] { FrameTap.start(window, dir) }
        #endif
        if !UserDefaults.standard.bool(forKey: "welcomed") { UserDefaults.standard.set(true, forKey: "welcomed"); openSettings() }
    }

    public func applicationWillTerminate(_ n: Notification) { link.stop() }
    public func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { openSettings(); return false }

    /// A file named "Artist - Title.lrc" in the app's folder wins over the internet.
    static func own(_ t: Track, in folder: URL) -> [String] {
        let name = "\(t.artist) - \(t.title)".map { "/:\\".contains($0) ? "_" : $0 }
        let file = folder.appendingPathComponent(String(name) + ".lrc")
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= LRCParser.maxBytes,
              let data = try? Data(contentsOf: file), let text = TextDecoding.decode(data) else { return [] }
        return [text]
    }

    private func spell() { engine.spell = settings.englishLetters ? Romanizer.line : { $0 } }

    private func translate() {
        translator.load(settings.translate ? lines : [])
        translationChanged()
        window.explain(settings.translate ? current.flatMap(translator.text) : nil)
    }

    private func translationChanged() {
        window.hasMeanings = settings.translate && translator.state != .notNeeded
        info.translation = switch translator.state {
        case .idle: ""
        case .notNeeded: "This song is already in English."
        case .working: "Translating this song…"
        case .ready: "This song is translated."
        case .unavailable(let why): why
        }
    }

    private func registerKeys() {
        info.taken = []
        hotKeys.values.forEach { $0.unregister() }
        guard settings.keysOn else { return }
        for a in KeyAction.allCases {
            guard let key = hotKeys[a], let combo = settings.keys[a] else { continue }
            key.onPress = { [weak self] in self?.perform(a) }
            if !key.register(combo) { info.taken.insert(a) }
        }
    }

    func perform(_ a: KeyAction) {
        switch a {
        case .next: link.press(.next)
        case .previous: link.press(.previous)
        case .playpause: link.press(.playpause)
        case .translation: settings.translate.toggle()
        case .captions: settings.captionsOn.toggle()
        }
    }

    private func update() {
        window.isPlaying = engine.isPlaying
        window.song = engine.track.map { Song(title: $0.title, artist: $0.artist, duration: $0.duration) }
        let song = engine.track.map { [$0.title, $0.artist].filter { !$0.isEmpty }.joined(separator: " · ") } ?? ""
        info.good = false
        if let p = link.problem { info.text = p }
        else if !link.isConnected { info.text = "Waiting for Chrome. Open the web player with the extension installed." }
        else {
            switch engine.status {
            case .noPlayer: info.text = "Chrome is connected. Play a song in the web player."
            case .searching: info.text = "Looking for lyrics: \(song)"
            case .ready(.synced): info.text = song; info.good = true
            case .ready(.instrumental): info.text = "Instrumental: \(song)"
            case .ready(.untimed): info.text = "Only lyrics without times exist: \(song)"
            case .ready(.onlineOff): info.text = "Lyrics lookup is switched off in Settings."
            case .ready(.failed): info.text = "Could not reach lrclib.net. Trying again soon."
            case .ready: info.text = "No timed lyrics: \(song)"
            }
        }
        item?.button?.toolTip = info.text
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, _ key: String = "", on: Bool? = nil, keys shortcut: KeyAction? = nil) {
            let combo = settings.keysOn ? shortcut.flatMap { info.taken.contains($0) ? nil : settings.keys[$0]?.label } : nil
            let i = NSMenuItem(title: title + (combo.map { "    " + $0 } ?? ""), action: action, keyEquivalent: key)
            i.target = self
            if let on { i.state = on ? .on : .off }
            menu.addItem(i)
        }
        add(info.text, nil)
        if engine.track != nil {
            menu.addItem(.separator())
            add(engine.isPlaying ? "Pause" : "Play", #selector(playPause), keys: .playpause)
            add("Next Song", #selector(next), keys: .next)
            add("Previous Song", #selector(previous), keys: .previous)
        }
        menu.addItem(.separator())
        add("Show Lyrics", #selector(toggle), on: settings.captionsOn, keys: .captions)
        add("Show English Translation", #selector(toggleTranslation), on: settings.translate, keys: .translation)
        add("Island at the Top", #selector(toggleIsland), on: settings.style.island)
        if !settings.style.island { add(window.isMoving ? "Finish Moving" : "Move Captions", #selector(move)) }
        add("Open My Lyrics Folder", #selector(openOwn))
        add("Settings…", #selector(openSettings), ",")
        menu.addItem(.separator())
        add("Quit Lyric Captions", #selector(quit), "q")
    }

    @objc private func playPause() { link.press(.playpause) }
    @objc private func next() { link.press(.next) }
    @objc private func previous() { link.press(.previous) }
    @objc private func toggle() { settings.captionsOn.toggle() }
    @objc private func toggleTranslation() { settings.translate.toggle() }
    @objc private func toggleIsland() { settings.style.island.toggle() }
    @objc private func move() { window.isMoving.toggle() }
    @objc private func openOwn() {
        try? FileManager.default.createDirectory(at: ownLyrics, withIntermediateDirectories: true)
        NSWorkspace.shared.open(ownLyrics)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: CaptionSettingsView(settings: settings, info: info)))
            w.title = "Lyric Captions"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settingsWindow = w
        }
        window.isPreviewing = true
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    public func windowWillClose(_ n: Notification) { window.isPreviewing = false }
}
