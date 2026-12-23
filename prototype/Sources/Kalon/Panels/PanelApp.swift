import SwiftUI

/// The panel program. The bar starts it when the pointer arrives and tells it what to open; it ends after a quiet while.
final class PanelApp: NSObject, NSApplicationDelegate {
    private static let patience = 45.0
    private static let patienceAfterPictures = 5.0  // nobody picks a wallpaper twice in a row, and pictures leave a lot of memory behind
    let file: SettingsFile
    private let input = FileHandle.standardInput
    private var shows = "", window: PanelWindow?, picker: WallpaperPicker?, keep: Keep?, music: Keep?, buffer = Data(), rest: Timer?, clicks: Any?,
        escape: EscapeKey?

    init(file: URL) {
        self.file = SettingsFile(file)
        super.init()
        Bridges.current = self
    }

    func applicationDidFinishLaunching(_: Notification) {
        input.readabilityHandler = { [weak self] pipe in
            let data = pipe.availableData
            DispatchQueue.main.async {
                if data.isEmpty { exit(0) }  // the bar is gone
                self?.receive(data)
            }
        }
        MusicSource.shared.artSize = 240
        use(settings)
        music = Keep([MusicSource.shared])  // the only source that needs a moment
        restSoon()
        warmUp()
    }
    /// The first panel would wait for the sound system, the Wi-Fi system and SwiftUI to wake up, a fifth of a second in all.
    /// The pointer is on its way to the bar now, so they wake up before the click.
    private func warmUp() {
        DispatchQueue.global(qos: .userInitiated).async {
            SoundSource.wake()
            WifiSource.wake()
        }
        DispatchQueue.main.async { [self] in
            guard !isOpen, Toasts.shared.isEmpty else { return }
            Skin.use(settings)
            let sample = PanelRequest(kind: SessionPanel.name, anchor: .zero, bar: .zero, edge: "top")
            let view = NSHostingView(rootView: SessionPanel.body(sample).font(face(13)).fixedSize())
            _ = view.fittingSize
            view.layoutSubtreeIfNeeded()
        }
    }
    private func receive(_ data: Data) {
        buffer += data
        while let end = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer.removeSubrange(...end)
            switch Wire.read(PanelOrder.self, line) {
            case .open(let request): open(request)
            case .close: close(tell: false)
            case .feed(_, let panel, let trusted): FeedModel.shared.load(panel, trusted: trusted)
            case .notes(let state): NoteSource.shared.load(state)
            case .toast(let note, let place): toast(note, place)
            case .held(let paths):
                HeldFiles.shared.load(paths)
                if paths.isEmpty, shows == "shelf" { close() }
            case nil: break
            }
        }
    }

    /// While the file has a mistake in it, the last good one still counts, just like in the bar.
    private var settings: Config { (try? Config(file: file)) ?? Skin.config ?? Config(user: [:], dir: file.url.deletingLastPathComponent()) }

    private func use(_ config: Config) {
        MusicSource.shared.player = config.player
        PrivacySource.shared.watchesScreen = config.watchesScreen
        WeatherSource.shared.use(town: config.str("weather", "town"), fahrenheit: config.str("weather", "units") == "fahrenheit")
    }

    // MARK: one panel at a time
    private var isOpen: Bool { window != nil || picker != nil }
    private func open(_ request: PanelRequest) {
        let config = settings.bar(request.name) ?? settings  // a panel looks like the bar it is at
        Skin.use(config)
        use(config)
        if let feed = request.feed { FeedModel.shared.load(feed, trusted: request.trusted) }
        if let past = request.past { SystemSource.shared.begin(with: past) }
        Motion.use(config)
        shows = request.kind
        rest?.invalidate()
        escape = EscapeKey { [weak self] in if let picker = self?.picker { picker.back() } else { self?.close() } }
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            // The bars decide about their own clicks. A hidden copy hears those meant for others.
            if !([request.bar] + request.bars.map(\.frame)).contains(where: { $0.contains(NSEvent.mouseLocation) }), !Rehearsal.quiet { self?.close() }
        }
        picker?.leave()
        picker = nil
        if request.kind == PanelRequest.wallpapers { openPicker(request, config) } else { openPanel(request, config) }
    }
    private func openPicker(_ request: PanelRequest, _ config: Config) {
        window?.leave()
        window = nil
        keep = nil
        Rehearsal.mark("open")
        let new = WallpaperPicker(config, at: request.bar, bars: request.bars) { [weak self] in self?.close() }
        new.tried = { [weak self] in self?.reply($0.map(PanelReply.preview) ?? .previewEnded) }
        picker = new
        new.show()
    }
    private func openPanel(_ request: PanelRequest, _ config: Config) {
        let kind = PanelKinds.find(request.kind)
        keep = Keep(kind?.needs ?? [])
        // One panel turns into the next. Only at another bar a new one begins.
        if let old = window, old.place != .init(request) {
            old.leave()
            window = nil
        }
        let stage = window ?? PanelWindow(.init(request)) { [weak self] in self?.close() }
        window = stage
        let content = kind?.body(request) ?? AnyView(Text("There is no panel called “\(request.kind)”."))
        stage.show(
            AnyView(content.font(face(13)).foregroundStyle(ink("on_surface")).padding(config.num("panel", "padding"))), at: request.anchor)
    }
    private func toast(_ note: Note, _ place: PanelOrder.Place) {
        if !isOpen { Skin.use(settings) }
        rest?.invalidate()
        Toasts.shared.empty = { [weak self] in self?.restSoon() }
        Toasts.shared.show(note, at: place) { [weak self] in self?.reply(.note($0, $1)) }
    }
    func close(tell: Bool = true) {
        guard isOpen else { return }
        if picker?.applied == true { reply(.previewKept) }
        window?.leave()
        picker?.leave()
        let patience = picker == nil ? Self.patience : Self.patienceAfterPictures
        (window, picker) = (nil, nil)
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        escape = nil
        keep = nil
        if tell { reply(.closed) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: tidy)
        restSoon(patience)
    }
    /// AppKit lets go of a closed panel only when the next event comes, and none may come any more. So here is an empty one.
    private func tidy() {
        let empty = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)
        if let empty { NSApp.postEvent(empty, atStart: false) }
    }
    private func restSoon(_ patience: Double = patience) {
        guard !isOpen, Toasts.shared.isEmpty else { return }
        rest?.invalidate()
        rest = .scheduledTimer(withTimeInterval: patience, repeats: false) { _ in exit(0) }
    }
    fileprivate func reply(_ reply: PanelReply) { try? FileHandle.standardOutput.write(contentsOf: Wire.line(reply) + [10]) }
}

extension PanelApp: Bridge {
    func openPanel(_ kind: String, from _: NSView?, widget: String?) { reply(.openPanel(kind, widget: widget)) }
    func openMenu(of app: String) { reply(.openMenu(app)) }
    func openSettings(_ page: String) {
        close()
        reply(.openSettings(page))
    }
    func send(_ message: String, _ value: SentValue?, to widget: String) { reply(.send(message, value: value, widget: widget)) }
    func change(_ change: BarChange) { reply(.change(change.words)) }
    func runCommand(_ command: String, for widget: String?) { reply(.command(command, widget: widget)) }
    func bar(_ order: BarOrder) {
        reply(.bar(order.rawValue))
        if order == .awake { AwakeSource.shared.soon() }
        if order == .lid { LidSource.shared.soon() }
    }
    func icon(_ name: String, shown: Bool) { reply(.icon(name, shown: shown)) }
    func set(volume: Float, of app: String) { reply(.volume(app, volume)) }
    func note(_ act: NoteAct, _ id: String?) { reply(.note(act, id)) }
    func held(_ act: HeldAct) { reply(.held(act)) }
    func star(wallpaper name: String) { reply(.star(wallpaper: name)) }
    func use(pickerLook name: String) { reply(.pickerLook(name)) }
    func put(_ key: String, _ literal: String, of widget: String) { reply(.put(widget: widget, key: key, literal: literal)) }
}
