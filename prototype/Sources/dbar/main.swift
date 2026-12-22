import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate!
    var configFile: URL, bars: [Bar] = [], problem: String?
    var config: Config! { get { Skin.config } set { Skin.config = newValue } }
    var theme: Theme! { get { Skin.theme } set { Skin.theme = newValue } }
    let panels = Panels()
    var hidden = false
    private var watchers: [String: DispatchSourceFileSystemObject] = [:], pending: DispatchWorkItem?, signals: [DispatchSourceSignal] = []
    init(config: URL) { configFile = config; super.init(); Self.shared = self }

    func applicationDidFinishLaunching(_: Notification) {
        Store.shared.listener = { [weak self] t in self?.bars.forEach { $0.refresh(t) } }
        reload()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.soon() }
        let d = DistributedNotificationCenter.default()
        d.addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in self?.soon() }
        d.addObserver(forName: .init("dbar.command"), object: nil, queue: .main) { [unowned self] n in
            guard let s = n.object as? String, let parts = try? JSONDecoder().decode([String].self, from: Data(s.utf8)), let first = parts.first else { return }
            if first == "push", parts.count == 3 {
                let new = Store.shared.scripts[parts[1]] == nil; defer { if new { self.reload() } }
                ScriptSource.accept(parts[1], Data(parts[2].utf8)) }
            else if first == "do", parts.count == 2 { Actions.perform(parts[1]) }
        }
        for s in [SIGTERM, SIGINT] {
            signal(s, SIG_IGN); let src = DispatchSource.makeSignalSource(signal: s, queue: .main); src.setEventHandler { NSApp.terminate(nil) }; src.resume(); signals.append(src)
        }
    }
    /// Prototype testing: --do ACTION runs one action after start, on this copy only.
    func later(_ action: String) { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Actions.perform(action) } }
    func applicationWillTerminate(_: Notification) { Sources.shared.stopAll() }

    private func soon() {
        pending?.cancel(); let w = DispatchWorkItem { [weak self] in self?.reload() }; pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    /// Re-reads settings and colours. A mistake in the file keeps the last working bar and shows where the mistake is.
    func reload(restart: Bool = false) {
        problem = nil
        do { config = try Config(file: configFile) } catch {
            problem = (error as? TomlError).map { "Settings line \($0.line): \($0.message)" } ?? "Cannot read settings"
            if config == nil { config = Config(user: [:], dir: configFile.deletingLastPathComponent()) }
        }
        if problem == nil { problem = SettingsList.unknown(in: config.user, config: config).first }
        theme = Theme(config: config); panels.close()
        if config.root.get(["launcher", "match_colors"]) as? Bool == true { let t = theme!; DispatchQueue.global(qos: .utility).async { Launcher.paint(t) } }
        ClockSource.showsSeconds = config.widgets.contains { config.type($0) == "clock" && (config.own($0, "format") as? String ?? "").contains("s") }
        let wanted = ["spotify": "com.spotify.client"][config.own("music", "player") as? String ?? "spotify"] ?? config.own("music", "player") as! String
        if wanted != MusicSource.player { Sources.shared.stopAll(); MusicSource.player = wanted }
        let old = bars; bars = (config.str("bar", "screens") == "main" ? Array(NSScreen.screens.prefix(1)) : NSScreen.screens).map { Bar(screen: $0, config: config, theme: theme) }
        if hidden { bars.forEach { $0.window_.orderOut(nil) } }
        old.forEach { b in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; b.window_.animator().alphaValue = 0 }) { b.window_.orderOut(nil); b.window_.contentView = nil }
        }
        Sources.shared.use(Set(config.widgets.compactMap { Topic(rawValue: config.type($0)) }).subtracting([.script]), config: config, restart: restart)
        watch([config.dir, config.dir.appendingPathComponent("looks"), config.dir.appendingPathComponent("extensions"), Theme.file(config).deletingLastPathComponent(), configFile, Theme.file(config), config.dir.appendingPathComponent("looks/\(config.str("bar", "look")).toml")])
    }
    /// Folders catch editors that replace the file; files catch tools that write in place.
    private func watch(_ urls: [URL]) {
        watchers.values.forEach { $0.cancel() }; watchers = [:]
        for u in urls {
            let fd = Darwin.open(u.path, O_EVTONLY); guard fd >= 0 else { continue }
            let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete], queue: .main)
            s.setEventHandler { [weak self] in self?.soon() }; s.setCancelHandler { Darwin.close(fd) }; s.resume(); watchers[u.path] = s
        }
    }

    /// Changes one setting in the user's file.
    func change(_ table: [String], _ key: String, _ value: Any) {
        let old = (try? String(contentsOf: configFile, encoding: .utf8)) ?? ""
        try? TomlEdit.set(old, table, key, value).write(to: configFile, atomically: true, encoding: .utf8); reload()
    }
    /// The settings app is a separate program, so it costs nothing while it is closed. "page" is where to start.
    func openSettings(_ page: String) {
        let c = NSWorkspace.OpenConfiguration(); c.arguments = ["--config", configFile.path, "--page", page]
        let app = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("dbar Settings.app")
        DistributedNotificationCenter.default().postNotificationName(.init("dbar.page"), object: page, userInfo: nil, deliverImmediately: true)
        NSWorkspace.shared.openApplication(at: app, configuration: c)
    }

    func menu() -> NSMenu {
        let m = NSMenu()
        func choices(_ title: String, _ key: String, _ list: [String]) {
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""), sub = NSMenu()
            for v in list { let e = NSMenuItem(title: v.capitalized, action: #selector(pick(_:)), keyEquivalent: ""); e.target = self; e.representedObject = "bar.\(key).\(v)"; e.state = config.str("bar", key) == v ? .on : .off; sub.addItem(e) }
            i.submenu = sub; m.addItem(i)
        }
        let looks = ((try? FileManager.default.contentsOfDirectory(atPath: config.dir.appendingPathComponent("looks").path)) ?? []).filter { $0.hasSuffix(".toml") }.map { String($0.dropLast(5)) }.sorted()
        choices("Position", "position", ["top", "bottom", "left", "right"]); choices("Look", "look", looks); m.addItem(.separator())
        for (t, a) in [("Settings…", "settings.open"), ("Edit the settings file", "bar.config"), ("Reload", "bar.reload"), ("Quit dbar", "bar.quit")] { let e = NSMenuItem(title: t, action: #selector(pick(_:)), keyEquivalent: ""); e.target = self; e.representedObject = a; m.addItem(e) }
        return m
    }
    @objc private func pick(_ i: NSMenuItem) { Actions.perform(i.representedObject as! String) }
}

let args = Array(CommandLine.arguments.dropFirst())
if let first = args.first, ["do", "push"].contains(first) {
    let body = String(decoding: try! JSONEncoder().encode(args), as: UTF8.self)
    DistributedNotificationCenter.default().postNotificationName(.init("dbar.command"), object: body, userInfo: nil, deliverImmediately: true)
    exit(0)
}
if args.first == "settings-list" { print(SettingsList.reference(), terminator: ""); exit(0) }
if args.first == "raymarch", args.count == 2, Bundle.main.bundleIdentifier == "dev.dbar.settings" {
    let m = SettingsModel(file: URL(fileURLWithPath: "/dev/null/none")); m.raymarch(args[1] == "on"); print(m.note ?? (Raymarch.connected(m.store) ? "connected" : "not connected")); exit(0)
}
if args.first == "selftest" { SelfTest.run() }
if args.first == "sandbox", args.count > 1, let e = Extension(URL(fileURLWithPath: args[1])) { print(e.sandbox(host: Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/dbar-lua").path)); exit(0) }
let file = args.firstIndex(of: "--config").map { URL(fileURLWithPath: args[$0 + 1]) } ?? {
    // Started without a file, the settings app opens the one the running bar uses.
    let used = UserDefaults(suiteName: "dev.dbar.shared")?.string(forKey: "config")
    return URL(fileURLWithPath: used.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil } ?? NSHomeDirectory() + "/.config/dbar/dbar.toml")
}()
if Bundle.main.bundleIdentifier == "dev.dbar.settings" { SettingsApp.main(file, page: args.firstIndex(of: "--page").map { args[$0 + 1] } ?? "open") }
let app = NSApplication.shared, delegate = AppDelegate(config: file)
app.setActivationPolicy(.accessory); app.delegate = delegate
if let i = args.firstIndex(of: "--do") { delegate.later(args[i + 1]) } else { UserDefaults(suiteName: "dev.dbar.shared")?.set(file.path, forKey: "config") }
app.run()
