import SwiftUI

/// The panel program. The bar starts it when the pointer arrives and tells it what to open; it ends after a quiet while.
final class PanelApp: NSObject, NSApplicationDelegate {
    private static let patience = 45.0
    private static let patienceAfterPictures = 5.0  // nobody picks a wallpaper twice in a row, and pictures leave a lot of memory behind
    let file: SettingsFile
    private let input = FileHandle.standardInput
    /// The last panel while it leaves.
    private weak var gone: PanelWindow?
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
        // While something is dragged Escape is left to macOS, where it ends the drag and not the panel.
        DragArea.changed = { [weak self] dragging in
            guard let self, isOpen else { return }
            if dragging { escape = nil } else { listenForEscape() }
        }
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
            case .close:  // not from under something that is being dragged out
                if DragArea.busy == nil { close(tell: false) } else { DragArea.then = { [weak self] in self?.close(tell: false) } }
            case .feed(_, let panel, let trusted, let files): FeedModel.shared.load(panel, trusted: trusted, files: files)
            case .button(let news): ControlExtension.load(news)
            case .notes(let state): NoteSource.shared.load(state)
            case .toast(let note, let place): toast(note, place)
            case .held(let paths):
                HeldFiles.shared.load(paths)
                if paths.isEmpty, shows == "shelf" { close() }
            case .airDrop(let paths):
                close()
                rest?.invalidate()
                AirDrop.shared.send(paths) { [weak self] in self?.restSoon() }
            case nil: break
            }
        }
    }

    /// While the file has a mistake in it, the last good one still counts, just like in the bar.
    private var settings: Config { (try? Config(file: file)) ?? Skin.config ?? Config(user: [:], dir: file.url.deletingLastPathComponent()) }

    private func use(_ config: Config) {
        CalendarSource.shared.choice = nil  // the file says it now
        MusicSource.shared.player = config.player
        PrivacySource.shared.watchesScreen = config.watchesScreen
        WeatherSource.shared.use(town: config.str("weather", "town"), fahrenheit: config.str("weather", "units") == "fahrenheit")
    }

    // MARK: one panel at a time
    /// The icon of another app whose menu is open.
    private(set) var menu: PanelRequest.AppMenu?
    private var isOpen: Bool { window != nil || picker != nil }
    private func open(_ request: PanelRequest) {
        let config = settings.bar(request.name) ?? settings  // a panel looks like the bar it is at
        Skin.use(config)
        use(config)
        if let feed = request.feed { FeedModel.shared.load(feed, trusted: request.trusted, files: request.files ?? [:]) }
        if let past = request.past { SystemSource.shared.begin(with: past) }
        Motion.use(config)
        DragArea.then = nil
        shows = request.kind
        menu = request.menu
        rest?.invalidate()
        listenForEscape()
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            // The bars decide about their own clicks. A hidden copy hears those meant for others.
            if !([request.bar] + request.bars.map(\.frame)).contains(where: { $0.holds(pointer: NSEvent.mouseLocation) }), !Rehearsal.quiet { self?.close() }
        }
        picker?.leave()
        picker = nil
        if request.kind == PanelRequest.wallpapers { openPicker(request, config) } else { openPanel(request, config) }
    }
    private func listenForEscape() {
        escape = EscapeKey { [weak self] in
            if let picker = self?.picker { picker.back() } else if ControlButtons.shared.editing { ControlButtons.shared.editing = false } else { self?.close() }
        }
    }
    /// For what is done with keys and not in a text field. A copy that is being checked leaves the keyboard where it is.
    func takeKeyboard() { DispatchQueue.main.async { if !Rehearsal.quiet { self.window?.makeKey() } } }  // when it is there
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
        if window == nil, let back = gone, back.place == .init(request), back.comesBack() { window = back }
        gone = nil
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
        gone = window
        picker?.leave()
        let patience = picker == nil ? Self.patience : Self.patienceAfterPictures
        (window, picker, menu) = (nil, nil, nil)
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        escape = nil
        keep = nil
        ControlButtons.shared.editing = false
        if tell { reply(.closed) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }  // a panel's worth of memory goes back to macOS
        restSoon(patience)
    }
    private func restSoon(_ patience: Double = patience) {
        guard !isOpen, Toasts.shared.isEmpty, !AirDrop.shared.busy else { return }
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
    func arrange(_ buttons: ButtonOrder) { reply(.buttons(buttons)) }
    func put(_ key: String, _ literal: String, of widget: String) { reply(.put(widget: widget, key: key, literal: literal)) }
    func calendar(_ change: CalendarChange) { reply(.calendar(change)) }
}
