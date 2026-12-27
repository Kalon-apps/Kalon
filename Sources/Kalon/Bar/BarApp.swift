import AppKit

/// The bar as a program: reads the settings, keeps the bars on each screen, and starts again when something changed.
final class BarApp: NSObject, NSApplicationDelegate {
    static var shared: BarApp!
    let file: SettingsFile, panels = PanelClient(), themer = Themer(), wallpapers = WallpaperTurn(), shelf = NotchShelf(), trail = LoadTrail(), zoom = Zoom(), hotKeys = HotKeys()
    var bars: [Bar] = []
    private(set) var problem: String?
    private(set) var theme: Theme
    var config: Config
    private var watch: FileWatch?, signals: [DispatchSourceSignal] = [], hidden = OutOfSight(), shown = Data(), permission: PermissionWait?

    init(file: URL) {
        self.file = SettingsFile(file)
        config = Config(user: [:], dir: file.deletingLastPathComponent())
        theme = Theme(config: config)
        super.init()
        Self.shared = self
        Bridges.current = self
    }

    func applicationDidFinishLaunching(_: Notification) {
        Source.heard = { [weak self] source in
            self?.bars.forEach { $0.refresh(source) }
            PopUps.shared.heard(source)
            Feeders.shared.heard(source)
            if source === Recorder.shared { self?.host() }
            if source === NoteSource.shared { self?.panels.notes() }
            if source === WorkspaceSource.shared { self?.makeWay() }
            if source === HeldFiles.shared {
                self?.panels.held()
                self?.shelf.showLip()
            }
        }
        Notifications.shared.show = { [weak self] in self?.panels.toast($0) }
        FeedSource.shared.heard = { [weak self] widget, feed in
            guard let self else { return }
            panels.feed(widget, feed)
            if Feeders.shared.visitors.contains(widget), feed.running != guests.contains(widget) { host() }
        }
        reload()
        watchGalene()
        if !Rehearsal.quiet {
            LidSource.tidy()
            // Notifications, the volume keys and the icons of the menu bar all need it.
            permission = PermissionWait(given: { AXIsProcessTrusted() }) { [weak self] in
                self?.reload(force: true)
                MenuBarIconsSource.shared.look()
            }
        }
        AppVolumes.shared.start()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.reload(force: true)
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) {
            [weak self] _ in self?.reload(force: true)
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("kalon.approved"), object: nil, queue: .main) { [weak self] _ in
            self?.reload(force: true)
        }
        DistributedNotificationCenter.default().addObserver(forName: SettingsFile.changed, object: nil, queue: .main) { [weak self] in
            if let self, $0.object as? String == file.url.real.path { reload() }
        }
        panels.preview.changed = { [weak self] in if let self, bars.contains(where: isInSight) { showBars() } }
        Command.listen { [weak self] in self?.obey($0) }
        for kind in [SIGTERM, SIGINT] {
            signal(kind, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: kind, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signals.append(source)
        }
    }
    func applicationWillTerminate(_: Notification) {
        zoom.stop()
        panels.quit()
        LidSource.shared.release()
        AppleMenuBar.use(false)
        AppVolumes.shared.stop()
        Notifications.shared.stop()
        Feeders.shared.stop()
        running.forEach { $0.turn(on: false) }
    }

    // MARK: settings
    /// Reads settings and colours again, and does nothing when neither changed. A mistake keeps the last working bar and says where it is.
    func reload(force: Bool = false, restart: Bool = false) {
        var next = config
        problem = nil
        do { next = try Config(file: file) } catch let error as TomlError { problem = "Settings line \(error.line): \(error.message)" } catch {
            problem = error.localizedDescription
        }
        if problem == nil { problem = next.problems.first }

        let files = [file.url] + next.files
        watch = FileWatch(files + files.map { $0.deletingLastPathComponent() } + [next.dir.appendingPathComponent("extensions")]) { [weak self] in
            self?.reload()
        }
        let state = files.map { (try? Data(contentsOf: $0)) ?? Data() }.reduce(into: Data(problem?.utf8 ?? "".utf8)) { $0 += $1 + [0] }
        guard force || restart || state != shown else { return }
        // Until the file has been read once without a mistake, "off" says nothing about what the person had.
        let had = read ? config.flag("calendar", "events") : nil
        read = read || problem == nil
        shown = state
        config = next
        // Switched on in the settings or in the file, by the person, just now: the moment to ask macOS.
        if Events.shouldAsk(wasOn: had, isOn: next.flag("calendar", "events"), access: Events.provider.access, byPanel: panelAsks) {
            Events.provider.ask { NextMeetingSource.shared.reload() }
        }
        theme = Theme(config: next)
        panels.preview.use(config, theme)
        show(restart: restart)
    }
    private func show(restart: Bool) {
        if !switching { panels.close() }
        ClockSource.shared.showsSeconds = config.inUse.contains { widget in
            config.type(widget) == "clock" && ["format", "vertical_format"].contains { (config.own(widget, $0) as? String ?? "").contains("s") }
        }
        MenuBarIconsSource.shared.peeks = config.own("tray", "real_icons") as? Bool ?? true
        MenuBarIconsSource.shared.colors = IconColors(config)
        MenuBarIconsSource.shared.hidden = Set((config.own("tray", "hide") as? [Any] ?? []).compactMap { $0 as? String })
        MenuBarIconsSource.shared.counts = config.own("tray", "badges") as? Bool ?? true
        MusicSource.shared.player = config.player
        PrivacySource.shared.watchesScreen = config.watchesScreen
        if ["match_colors", "match_shape"].contains(where: { config.root.get(["launcher", $0]) as? Bool == true }), !Rehearsal.quiet {
            let theme = theme
            let config = config
            DispatchQueue.global(qos: .utility).async { Launcher.paint(theme, config) }
        }

        welcome(Feeders.shared.busy(config))
        showBars()
        PopUps.shared.use(config, theme)
        Notifications.shared.use(config)
        listen()
        PopUps.shared.settle()
        Feeders.shared.use(config, restart: restart)
        Recorder.shared.follow(config)
        themer.use(config, file.url)
        wallpapers.use(config, file.url)
        shelf.use(config, theme)
        trail.use(config)
        zoom.use(config, restart: restart)
        hotKeys.use(Zoom.shortcuts(config))
        LoginItem.use(config.flag("bar", "start_at_login"))
        AppleMenuBar.use(config.flag("bar", "hide_apple_menu"))
        WindowRoom.shared.use(
            config.flag("bar", "wm_room"), bars: Bar.room(bars), gap: Double(config.num("bar", "wm_gap")),
            notch: Double(NSScreen.screens.first?.safeAreaInsets.top ?? 0))
    }
    /// Extensions that only have a button in the control center and are in the middle of something. The bar shows them for as long.
    private var guests: [String] = []
    private func welcome(_ new: [String]) {
        Widget.mustShow.subtract(guests)
        Widget.mustShow.formUnion(new)
        guests = new
        for name in new where FeedSource.shared.feeds[name] == nil {  // it only just starts, and its place shall be in sight already
            guard let ext = Extension.installed(name, config.dir) else { continue }
            var first = Feed(icon: ext.icon)
            first.running = true  // or the bar would drop it again before it has said a word
            FeedSource.shared.accept(first, for: name)
        }
    }
    func host() {
        let now = Feeders.shared.busy(config)
        guard now != guests else { return }
        welcome(now)
        showBars()
        listen()
        Feeders.shared.use(config)
    }
    /// The control center opens, or its program ended. What only has a button there comes and goes with it.
    func visit(_ on: Bool) {
        guard on != Feeders.shared.visited else { return }
        Feeders.shared.visited = on
        guard !Feeders.shared.visitors.isEmpty else { return }
        listen()
        Feeders.shared.use(config)
    }
    /// In their own colours, or in those being tried on.
    private func showBars() {
        hidden.forget(allBut: config.barsOn.map(\.name))
        var old = bars
        bars = Bar.all(config.hosting(guests), panels.preview.theme ?? theme, problem: problem, on: NSScreen.screens, hidden: hidden.names, after: &old)
        for bar in bars where !isInSight(bar) { bar.panel.orderOut(nil) }
        old.forEach { $0.remove() }
    }
    /// Where the bars in sight are, for everything that has to keep clear of them.
    var standing: [Standing] { bars.filter(isInSight).map(\.standing) }
    /// The one a panel belongs to that no click asked for: where its widget is, or else the main one.
    func bar(opening kind: String, _ widget: String?) -> Bar? { Bar.opening(kind, widget, in: bars.filter(isInSight)) ?? Bar.opening(kind, widget, in: bars) }
    private func isInSight(_ bar: Bar) -> Bool { !hidden.names.contains(bar.name) && !bar.makesWay(for: covered) }
    /// The displays that a window covered when the bars were last put in or out of sight.
    private var covered: Set<CGDirectDisplayID> = []
    /// A window that covers a whole display has nothing of Kalon over it, and the bars are back at once when it is gone.
    private func makeWay() {
        guard covered != WorkspaceSource.shared.covered else { return }
        let before = bars.filter(isInSight).count
        covered = WorkspaceSource.shared.covered
        if bars.filter(isInSight).count < before { panels.close() }
        bars.forEach { isInSight($0) ? $0.panel.orderFrontRegardless() : $0.panel.orderOut(nil) }
        shelf.showLip()
    }
    /// Hides or shows all bars, or one.
    private func turn(_ name: String?) {
        hidden.turn(name, of: config.barsOn.map(\.name))
        if !bars.allSatisfy(isInSight) { panels.close() }
        if problem != nil { showBars() }  // another bar may have to say it now
        bars.forEach { if !isInSight($0) { $0.panel.orderOut(nil) } }
        bars.filter(isInSight).forEach { $0.panel.orderFrontRegardless() }
    }
    /// Galene is only listened to while it runs, when no widget asks for its workspaces. When it ends, it is opened again if it wants that.
    private var galene: AppWatch?, keeper: GaleneKeeper?, leaving: WorkspaceWatch?
    private func watchGalene() {
        guard WindowManager.known.contains(where: { WindowManager.isGalene($0.app) && $0.isHere }) else { return }
        if !Rehearsal.quiet {
            let keeper = GaleneKeeper()
            keeper.began(NSWorkspace.shared.runningApplications)
            leaving = WorkspaceWatch(NSWorkspace.willPowerOffNotification) { _ in keeper.leaving = Date() }
            self.keeper = keeper
        }
        galene = AppWatch(
            started: { [weak self] in
                self?.keeper?.began($0)
                guard $0.contains(where: { WindowManager.isGalene($0.bundleIdentifier) }) else { return }
                WorkspaceSource.shared.listenAgain()
                self?.listen()
            },
            ended: { [weak self] in
                self?.keeper?.ended($0)
                if $0.contains(where: { WindowManager.isGalene($0.bundleIdentifier) }) { self?.listen() }
            })
    }
    /// Only the sources that something on show needs are running.
    private var running: [Source] = []
    private func listen() {
        let extensions = Feeders.shared.needs(config)
        MusicSource.shared.follows = extensions.contains { $0 === MusicSource.shared }  // lyrics must notice a jump
        let needed =
            config.inUse.flatMap { WidgetKinds.find(config.type($0)).needs($0, config) } + PopUps.shared.needs + extensions
            + (LidSource.shared.on ? [BatterySource.shared] : []) + (WorkspaceSource.shared.tellsWhatIsCovered ? [WorkspaceSource.shared] : [])
        for source in running where !needed.contains(where: { $0 === source }) { source.turn(on: false) }
        running = needed
        running.forEach { $0.turn(on: true) }
    }
    /// While a switch in the bar's menu is pressed, that menu stays open.
    private var switching = false
    /// While the calendar panel switches events on, it asks macOS itself.
    private var panelAsks = false
    private var read = false
    private func switching(_ change: () -> Void) {
        switching = true
        change()
        switching = false
    }
    private func flip(_ key: String) { switching { write("bar", key, !config.flag("bar", key)) } }
    /// Changes one setting in the person's own file.
    private func write(_ table: String, _ key: String, _ value: Any) {
        attempt { try file.put(table, key, value) }
    }
    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            reload()
        } catch {
            problem = error.localizedDescription
            show(restart: false)
        }
    }

    /// What was chosen in the calendar panel, which stays open.
    func calendar(_ change: CalendarChange) {
        panelAsks = true
        switch change {
        case .on: switching { write("calendar", "events", true) }
        case .leftOut(let ids): switching { write("calendar", "left_out", ids as [Any]) }
        case .answered: NextMeetingSource.shared.reload()
        }
        panelAsks = false
    }

    /// Shows or hides one of other apps' icons.
    func icon(_ name: String, shown: Bool) {
        let hidden = (config.root.get(["widget", "tray", "hide"]) as? [Any] ?? []).compactMap { $0 as? String }.filter { $0 != name }
        switching { write("widget.tray", "hide", (shown ? hidden : hidden + [name]) as [Any]) }
    }

    /// A change made in a widget's menu, which stays open for the next one.
    func put(_ key: String, _ literal: String, of widget: String) {
        switching { attempt { try WidgetMenu.write(literal, to: key, of: widget, in: file) } }
    }

    // MARK: other programs
    /// Anyone on this Mac can send these, so they count as a stranger's.
    private func obey(_ command: Command) {
        switch command {
        case .act(let action): Recorder.shared.fromOutside { Actions.perform(action, by: .stranger) }
        case .notify(let title, let text): Notifications.shared.deliver(Note(app: "Kalon", title: title, body: text))
        case .push(let widget, let text):
            let new = FeedSource.shared.feeds[widget] == nil
            FeedSource.shared.accept(Feed(Data(text.utf8)), for: widget)
            if new { reload(force: true) }
        }
    }
}

extension BarApp: Bridge {
    func openPanel(_ kind: String, from view: NSView?, widget: String?) { panels.toggle(kind, from: view, widget: widget) }
    func openMenu(of app: String) { _ = (bars.filter(isInSight) + bars).contains { $0.openMenu(of: app) } }
    func send(_ message: String, _ value: SentValue?, to widget: String) { Feeders.shared.send(widget, message, value) }
    func runCommand(_ command: String, for widget: String?) {
        run("/bin/sh", ["-c", command], folder: config.dir.path) { _ in if let widget { Feeders.shared.refresh(widget) } }
    }
    /// The settings app is a separate program, so it costs nothing while it is closed.
    func openSettings(_ page: String) {
        panels.close()
        let start = NSWorkspace.OpenConfiguration()
        start.arguments = ["--config", file.url.path, "--page", page]
        DistributedNotificationCenter.default().postNotificationName(.init("kalon.page"), object: page, userInfo: nil, deliverImmediately: true)
        NSWorkspace.shared.openApplication(
            at: Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Kalon Settings.app"), configuration: start)
    }
    func change(_ change: BarChange) {
        switch change {
        case .position(let edge, let name):
            guard let name = known(name) else { return }
            attempt { try file.edit { TomlEdit.set($0, Bars.section(name), "position", edge) } }
        case .toggle(let name): if let name = known(name) { turn(name) }
        case .look(let name): if Shelf.take("looks/\(name).toml", into: config.dir) { write("bar", "look", name) }
        case .colors(let name): if name == "wallpaper" || Shelf.take("palettes/\(name).json", into: config.dir) { write("theme", "source", name) }
        case .mode(let side): if !Theme.followsMac(config) { switching { write("theme", "mode", side) } }
        case .use(let name):
            let bars = SavedBars(file)
            attempt { try bars.use(Actions.near(name, in: bars.names) ?? name) }
        case .save(let name):
            switching { attempt { try SavedBars(file).save(name) } }
            LauncherCommands.offer(SavedBars(file).names, for: "bar.use")
        case .desktop(let name):
            let desktops = SavedDesktops(file)
            attempt { try desktops.use(Actions.near(name, in: desktops.names) ?? name) }
        }
    }
    /// The bar that these letters fit.
    private func known(_ name: String) -> String? {
        let found = Actions.near(name, in: config.names)
        if found == nil { NSLog("Kalon: there is no bar called “\(name)”") }
        return found
    }
    func held(_ act: HeldAct) { HeldFiles.shared.perform(act) }
    func star(wallpaper name: String) { switching { write("wallpaper", "favorites", config.favorites("wallpaper", turning: name) as [Any]) } }
    func use(pickerLook name: String) { switching { write("picker", "look", name) } }
    func arrange(_ buttons: ButtonOrder) { switching { attempt { try file.edit { buttons.text($0, instead: config) } } } }
    func note(_ act: NoteAct, _ id: String?) { Notifications.shared.perform(act, on: id) }
    func set(volume: Float, of app: String) { AppVolumes.shared.set(app, volume) }
    func bar(_ order: BarOrder) {
        switch order {
        case .toggle: turn(nil)
        case .reload: reload(restart: true)
        case .config: NSWorkspace.shared.open(file.url)
        case .quit: NSApp.terminate(nil)
        case .appleMenu: flip("hide_apple_menu")
        case .wmRoom: flip("wm_room")
        case .next: if let name = SavedBars(file).next { change(.use(name)) }
        case .wallpaper: wallpapers.next()
        case .desktopBack: attempt { try SavedDesktops(file).goBack() }
        case .awake: AwakeSource.toggle()
        case .zoomIn: zoom.obey(.in)
        case .zoomOut: zoom.obey(.out)
        case .zoomReset: zoom.obey(.reset)
        case .zoomToggle: zoom.obey(.toggle)
        case .recordToggle, .recordScreen, .recordRegion, .recordWindow, .recordStop, .recordOpen, .recordShow, .recordCopy, .recordShrink,
            .shotScreen, .shotRegion, .shotWindow, .shotOpen, .shotShow, .shotCopy:
            Recorder.shared.willStart = { [weak self] in self?.panels.close() }
            Recorder.shared.panels = { [weak self] in self?.panels.id }
            Recorder.shared.seen = { [weak self] name in
                self?.host()
                return self.map { $0.bars.filter($0.isInSight).contains { $0.shows(name) } } ?? true
            }
            let shot = order.rawValue.hasPrefix("shot")
            Recorder.shared.obey(order.rawValue.dropFirst(shot ? "shot".count : "record".count).lowercased(), config, shot: shot)
        case .lid:
            LidSource.shared.toggle()
            listen()  // it has to know the battery
        }
    }
}
