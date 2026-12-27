import AppKit

/// The bar's side of panels. They live in a program of their own, so the bar never loads what panels need and stays small,
/// and a fault in a panel cannot take the bar down. That program ends by itself after a quiet while.
final class PanelClient {
    /// Whatever ends the picker ends its colours: another panel, a click on the bar, or a program that is gone.
    private(set) var open: PanelRequest? { didSet {
        if open?.kind != PanelRequest.wallpapers { preview.end() }
        if let menu = oldValue?.menu, open?.menu?.pid != menu.pid { MenuBarIconsSource.shared.used(menu.pid) }
    } }
    let preview = ColorPreview()
    var isOpen: Bool { open != nil }
    /// The last one, open or not. What is opened from it stays at its bar.
    private var last: PanelRequest?
    private var here: Bar? { last.flatMap { last in BarApp.shared.bars.first { $0.name == last.name && $0.screen.frame.intersects(last.bar) } } }
    var isRunning: Bool { program.isRunning }
    var id: pid_t? { program.id }
    private lazy var program = makeProgram()
    private let recipe: () -> Child.Recipe
    /// Tests start something else.
    init(
        _ recipe: @escaping () -> Child.Recipe = {
            .init(program: Bundle.main.executablePath!, arguments: ["--panels", "--config", BarApp.shared.file.url.path], environment: SpareMemory.environment)
        }
    ) { self.recipe = recipe }

    /// Starts the panel program ahead of a click, so the first panel is there at once.
    func prepare() { program.start() }

    func toggle(_ kind: String, from view: NSView?, widget: String?, at bar: Bar? = nil) {
        // One that is in no bar has its page in the control center.
        if widget == nil, Feeders.shared.visitors.contains(kind) {
            toggle("control." + ControlExtension.page(kind), from: view, widget: nil, at: bar)
            return
        }
        // "panel.lyrics" opens what the widget of that name would show.
        if widget == nil, FeedSource.shared.feeds[kind] != nil {
            toggle("script", from: view ?? bar?.widget(kind) ?? BarApp.shared.bar(opening: kind, kind)?.widget(kind), widget: kind, at: bar)
            return
        }
        if kind == "widget", widget == nil { return }  // a widget's menu is nobody's without a widget
        var request = request(kind, widget, view, view?.bounds, at: bar)
        if kind == "script" {
            guard let feed = FeedSource.shared.feeds[widget ?? ""], !feed.panel.isEmpty else { return }
            request.feed = JSON.data(feed.panel)
            request.trusted = feed.trusted
            request.files = Recorder.shared.files(for: widget ?? "")
        }
        toggle(request, moving: view != nil)
    }
    /// Below something that is not part of a bar, such as the notch.
    func toggle(_ kind: String, under box: NSRect, beside bars: [Standing] = []) {
        toggle(PanelRequest(kind: kind, anchor: box, bar: box, edge: "top", bars: bars))
        last = nil
    }
    /// The bar's own menu, where it was clicked.
    func openOwnMenu(in bar: Bar, at spot: NSPoint) { toggle(request("bar", nil, bar, NSRect(origin: spot, size: .zero)), moving: true) }
    func openMenu(of icon: MenuBarIcon, from view: NSView, box: NSRect) {
        var request = request("menu", nil, view, box)
        request.menu = .init(pid: icon.pid, index: icon.index, name: icon.name, count: icon.count, said: icon.said)
        toggle(request, moving: true)
    }
    func close() {
        if isOpen {
            open = nil
            tell(.close)
        }
    }
    func quit() {
        program.stop()
        open = nil
    }

    /// Keeps an open script panel up to date.
    func feed(_ widget: String, _ feed: Feed) {
        if open?.kind.hasPrefix("control") == true, Feeders.shared.buttons.contains(widget) { button(widget, feed) }
        guard open?.kind == "script", open?.widget == widget, let data = JSON.data(feed.panel) else { return }
        // Anyone may have changed it since it opened.
        tell(.feed(widget: widget, panel: data, trusted: feed.trusted, files: Recorder.shared.files(for: widget)))
    }

    private func button(_ id: String, _ feed: Feed) { tell(.button(.init(id, feed, files: Recorder.shared.files(for: id)))) }

    /// The panel program shows the AirDrop window, so the bar never loads it.
    func airDrop(_ paths: [String]) {
        close()
        prepare()
        tell(.airDrop(paths))
    }
    func held() { if open?.kind == "shelf" { tell(.held(HeldFiles.shared.paths)) } }
    func notes() { if open?.kind.hasPrefix("control") == true { tell(.notes(NoteSource.shared.state)) } }
    func toast(_ note: Note) {
        prepare()
        let screen = BarApp.shared.bar(opening: "control", nil)?.screen ?? NSScreen.screens.first
        tell(.toast(note, .init(screen: screen?.frame ?? .zero, bars: BarApp.shared.standing)))
    }

    /// Asked for a second time it closes. A click on the same widget in another bar brings it there instead.
    private func toggle(_ request: PanelRequest, moving: Bool = false) {
        if let open, open.identity == request.identity, !moving || open.isAt(request) {
            close()
            return
        }
        (open, last) = (request, request)
        prepare()
        var request = request
        if request.kind.hasPrefix("control") {
            tell(.notes(NoteSource.shared.state))
            request.past = BarApp.shared.trail.past
            // Their last words, so that they have something to say at once.
            for id in Feeders.shared.buttons { button(id, FeedSource.shared.feeds[id] ?? Feed()) }
        }
        if request.kind == "shelf" {
            HeldFiles.shared.load(HeldFiles.shared.paths)
            tell(.held(HeldFiles.shared.paths))
        }
        tell(.open(request))
        // What the bar does not run by itself runs from now on, until the panel program ends. After the panel, which does not wait for it.
        if request.kind.hasPrefix("control") || Feeders.shared.visitors.contains(request.widget) { BarApp.shared.visit(true) }
    }
    /// Without a view, the panel appears where the last one was, or in the middle of its bar. Without any bar it hangs below the notch.
    private func request(_ kind: String, _ widget: String?, _ view: NSView?, _ box: NSRect?, at place: Bar? = nil) -> PanelRequest {
        let bar = view.flatMap { $0.window?.contentView as? Bar } ?? place ?? BarApp.shared.bar(opening: kind, widget)
        let frame = bar?.panel.frame ?? NotchShelf.place
        let spot =
            view.flatMap { view in view.window?.convertToScreen(view.convert(box ?? view.bounds, to: nil)) } ?? (open?.bar == frame ? open?.anchor : nil)
            ?? NSRect(x: frame.midX, y: frame.midY, width: 0, height: 0)
        return PanelRequest(kind: kind, widget: widget ?? "", anchor: spot, bar: frame, edge: bar?.position ?? "top", name: bar?.name ?? Config.main, bars: BarApp.shared.standing)
    }
    private func tell(_ order: PanelOrder) { program.send(Wire.line(order)) }

    private func makeProgram() -> LineProcess {
        let program = LineProcess(recipe(), restarts: false) { [weak self] in
            if let reply = Wire.read(PanelReply.self, $0) { self?.hear(reply) }
        }
        program.finished = { [weak self] in
            self?.open = nil
            BarApp.shared?.visit(false)
        }
        return program
    }
    private func hear(_ reply: PanelReply) {
        var app: BarApp { BarApp.shared }
        switch reply {
        case .closed: open = nil
        case .openPanel(let kind, let widget): toggle(kind, from: nil, widget: widget, at: here)
        case .openMenu(let name): app.openMenu(of: name)
        case .openSettings(let page): app.openSettings(page)
        case .send(let message, let value, let widget): app.send(message, value, to: widget)
        case .change(let words): BarChange(words).map(app.change)
        case .command(let command, let widget): app.runCommand(command, for: widget)
        case .icon(let name, let shown): app.icon(name, shown: shown)
        case .bar(let order): BarOrder(rawValue: order).map(app.bar)
        case .note(let act, let id): app.note(act, id)
        case .held(let act): app.held(act)
        case .preview(let colors): if open?.kind == PanelRequest.wallpapers { preview.wear(colors) }  // it may be closed by now
        case .previewEnded: preview.end()
        case .previewKept: preview.keep()
        case .star(let name): app.star(wallpaper: name)
        case .pickerLook(let name): app.use(pickerLook: name)
        case .buttons(let order): app.arrange(order)
        case .put(let widget, let key, let literal): app.put(key, literal, of: widget)
        case .calendar(let change): app.calendar(change)
        case .volume(let name, let level): app.set(volume: level, of: name)
        }
    }
}
