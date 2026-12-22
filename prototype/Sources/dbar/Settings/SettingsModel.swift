import SwiftUI

/// Where a setting is being edited.
enum Target: Hashable {
    case bar, style, panel, theme, wallpaper, pair, launcher([String]), group(String), widget(String), state(String, String)
    var path: [String] {
        switch self {
        case .bar: ["bar"]; case .style: ["style"]; case .panel: ["panel"]; case .theme: ["theme"]; case .wallpaper: ["wallpaper"]
        case .pair: ["launcher"]; case .launcher(let p): ["launcher"] + p
        case .group(let g): ["group", g]; case .widget(let w): ["widget", w]; case .state(let w, let s): ["widget", w, s]
        }
    }
}

/// The user's file, open for editing. Every change is written to it at once; the bar notices and redraws.
final class SettingsModel: ObservableObject {
    let file: URL
    @Published private(set) var config: Config
    @Published private(set) var problem: String?
    @Published var page = "layout"
    @Published var widget = "clock"
    @Published var note: String?
    @Published var query = ""
    @Published var searching = 0             // goes up when ⌘F is pressed
    @Published var lookPart = "bar"
    @Published var launcherPart = "look"
    let launcher = Launcher()
    enum Step { case file(String), launcher([String], String, Any?) }
    func remember(_ s: Step) { history.append(s); if history.count > 100 { history.removeFirst() }; lastEdit = nil }
    var catchUp: DispatchWorkItem?, needsColours = false
    @objc func startSearch() { searching += 1 }
    private var text: String, history: [Step] = [], lastEdit: (path: [String], at: Date)?, saving: DispatchWorkItem?, watcher: DispatchSourceFileSystemObject?, colours: DispatchSourceFileSystemObject?
    var dir: URL { config.dir }
    var store: URL { Store.shelf }

    init(file: URL) {
        self.file = file; text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        config = Config(user: (try? Toml.parse(text)) ?? [:], dir: file.deletingLastPathComponent())
        parse(); watch()
    }
    private func parse() {
        do { let t = try Toml.parse(text); config = Config(user: t, dir: dir); problem = SettingsList.unknown(in: t, config: config).first } catch {
            problem = (error as? TomlError).map { "Line \($0.line) of the settings file: \($0.message)" }
        }
        Skin.config = config; Skin.theme = Theme(config: config)
    }
    func redraw() { parse(); objectWillChange.send() }

    private func watch() {
        func follow(_ u: URL, _ run: @escaping () -> Void) -> DispatchSourceFileSystemObject? {
            let fd = Darwin.open(u.path, O_EVTONLY); guard fd >= 0 else { return nil }
            let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename], queue: .main)
            s.setEventHandler(handler: run); s.setCancelHandler { Darwin.close(fd) }; s.resume(); return s
        }
        watcher = follow(dir) { [weak self] in
            guard let self, self.saving == nil, let now = try? String(contentsOf: self.file, encoding: .utf8), now != self.text else { return }
            self.text = now; self.redraw()
        }
        colours = follow(Theme.file(config).deletingLastPathComponent()) { [weak self] in DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.redraw() } }
        DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in self?.redraw() }
    }

    // MARK: reading
    func own(_ t: Target, _ k: String) -> Any? { if case .launcher(let p) = t { return launcher.table.get(p + [k]) }; return config.user.get(t.path + [k]) }
    /// What applies when this place does not set it itself.
    func inherited(_ t: Target, _ s: Setting) -> Any? {
        let k = s.key
        switch t {
        case .widget(let w):
            if let v = config.base.get(t.path + [k]) { return v }
            if let g = config.groupOf[w], !Config.boxOnly.contains(k), let v = config.root.get(["group", g, k]) { return v }
            if s.type == "action" { return Actions.defaults[config.type(w)]?[k] }
            return (Config.notShared.contains(k) && config.groupOf[w] != nil ? nil : config.root.get(["style", k])) ?? s.fallback
        case .state(let w, let st): return config.base.get(t.path + [k]) ?? (k == "width" ? config.root.get(["widget", w, k]) : config.style(w, k, st)) ?? s.fallback
        case .group: if let v = config.base.get(t.path + [k]) { return v }; return ["padding", "margin", "gap", "separator"].contains(k) ? nil : config.root.get(["style", k]) ?? s.fallback
        case .launcher: return s.fallback
        default: return config.base.get(t.path + [k]) ?? s.fallback
        }
    }

    // MARK: writing
    func set(_ t: Target, _ k: String, _ v: Any?) { if case .launcher(let p) = t { setLauncher(p, k, v); return }; edit(t.path + [k]) { TomlEdit.set($0, t.path, k, v) } }
    private func edit(_ path: [String], _ change: (String) -> String) {
        let new = change(text); guard new != text else { return }
        if lastEdit?.path != path || Date().timeIntervalSince(lastEdit!.at) > 1 { remember(.file(text)) }     // a whole drag is one undo step
        lastEdit = (path, Date()); text = new; parse(); save()
    }
    private func save() {
        guard saving == nil else { return }
        let w = DispatchWorkItem { [weak self] in guard let self else { return }; self.saving = nil; try? self.text.write(to: self.file, atomically: true, encoding: .utf8) }
        saving = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: w)
    }
    var canUndo: Bool { !history.isEmpty }
    @objc func undo() { 
        switch history.popLast() {
        case .file(let t): text = t; lastEdit = nil; parse(); save()
        case .launcher(let p, let k, let v): setLauncher(p, k, v, undoing: true)
        case nil: break
        }
    }

    // MARK: layout
    struct Entry: Identifiable, Equatable { var group: String?, widgets: [String]; var id: String { group.map { "g:" + $0 } ?? "w:" + (widgets.first ?? "") } }
    static let sides = ["left", "center", "right"]
    func lanes() -> [String: [Entry]] {
        var used = Set((config.root["group"] as? Table ?? [:]).keys), out: [String: [Entry]] = [:]
        for s in Self.sides {
            out[s] = config.groups(s).map { g in
                if g.name != nil || g.widgets.count == 1 { return Entry(group: g.name, widgets: g.widgets) }
                var n = 1; while used.contains("group-\(n)") { n += 1 }; used.insert("group-\(n)"); return Entry(group: "group-\(n)", widgets: g.widgets)
            }
        }
        return out
    }
    var available: [String] {
        let shown = Set(config.widgets), custom = (config.user["widget"] as? Table ?? [:]).filter { ($0.value as? Table)?["run"] != nil || ($0.value as? Table)?["type"] != nil }.keys.sorted()
        return (["clock", "workspaces", "music", "tray", "brightness", "volume", "wifi", "bluetooth", "battery", "control", "privacy", "app"] + Extension.list(dir.appendingPathComponent("extensions")).map(\.id) + custom).filter { !shown.contains($0) }
    }
    enum Place: Equatable { case before(String), end(String), inGroup(String), out }      // before an item, at the end of a side, inside a group, not in the bar

    /// item is "w:clock" or "g:system".
    func move(_ item: String, to place: Place) {
        var l = lanes(); let name = String(item.dropFirst(2)), isGroup = item.hasPrefix("g:")
        if case .before(let t) = place, t == item { return }
        if isGroup, case .inGroup = place { return }
        var moved = Entry(group: isGroup ? name : nil, widgets: isGroup ? [] : [name])
        for s in Self.sides {
            if isGroup, let i = l[s]!.firstIndex(where: { $0.group == name }) { moved = l[s]!.remove(at: i) }
            if !isGroup { l[s] = l[s]!.compactMap { e in var e = e; if e.group == nil { return e.widgets == [name] ? nil : e }; e.widgets.removeAll { $0 == name }; return e } }
        }
        switch place {
        case .out: break
        case .end(let s): l[s]!.append(moved)
        case .inGroup(let g): for s in Self.sides { if let i = l[s]!.firstIndex(where: { $0.group == g }) { l[s]![i].widgets.append(name) } }
        case .before(let t):
            for s in Self.sides {
                if let i = l[s]!.firstIndex(where: { $0.id == t }) { l[s]!.insert(moved, at: i); break }
                if let i = l[s]!.firstIndex(where: { $0.group != nil && $0.widgets.contains(String(t.dropFirst(2))) }) {
                    guard !isGroup else { return }
                    l[s]![i].widgets.insert(name, at: l[s]![i].widgets.firstIndex(of: String(t.dropFirst(2)))!); break
                }
            }
        }
        write(l)
    }
    /// A second clock, a gap or a piece of text: as many as you like.
    func add(_ type: String) {
        var n = 1; let used = config.user["widget"] as? Table ?? [:]; while used["\(type)-\(n)"] != nil { n += 1 }
        let name = "\(type)-\(n)"; edit(["add", name]) { TomlEdit.set($0, ["widget", name], "type", type) }
        move("w:" + name, to: .end("left")); widget = "widget." + name; page = "widgets"
    }
    /// Only for the ones made with add.
    func canDelete(_ w: String) -> Bool { config.user.get(["widget", w, "type"]) != nil }
    func delete(_ w: String) { if config.widgets.contains(w) { move("w:" + w, to: .out) }; edit(["delete", w]) { TomlEdit.remove($0, ["widget", w]) }; widget = "clock" }
    /// Puts a widget into a new group where it stands.
    func group(_ w: String) {
        var l = lanes(), n = 1; let used = Set((config.root["group"] as? Table ?? [:]).keys); while used.contains("group-\(n)") { n += 1 }
        for s in Self.sides { if let i = l[s]!.firstIndex(where: { $0.group == nil && $0.widgets == [w] }) { l[s]![i].group = "group-\(n)" } }
        write(l)
    }
    func ungroup(_ g: String) {
        var l = lanes(); for s in Self.sides { l[s] = l[s]!.flatMap { e in e.group == g ? e.widgets.map { Entry(group: nil, widgets: [$0]) } : [e] } }
        write(l, removing: g)
    }
    private func write(_ l: [String: [Entry]], removing: String? = nil) {
        edit(["layout", UUID().uuidString]) { t in
            var t = t
            for s in Self.sides { let v = l[s]!.map { $0.group ?? $0.widgets[0] }; if v != (config.root.get(["bar", s]) as? [Any])?.compactMap({ $0 as? String }) { t = TomlEdit.set(t, ["bar"], s, v as [Any]) } }
            for e in l.values.joined() { if let g = e.group, e.widgets != (config.root.get(["group", g, "widgets"]) as? [Any])?.compactMap({ $0 as? String }) { t = TomlEdit.set(t, ["group", g], "widgets", e.widgets as [Any]) } }
            return removing.map { TomlEdit.remove(t, ["group", $0]) } ?? t
        }
    }

    // MARK: extensions, looks and palettes
    func install(_ e: Extension) {
        let to = dir.appendingPathComponent("extensions/\(e.id)"), f = FileManager.default
        do { try f.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); if f.fileExists(atPath: to.path) { try f.removeItem(at: to) }; try f.copyItem(at: e.dir, to: to) } catch { note = "Could not install \(e.name): \(error.localizedDescription)" }
        redraw()
    }
    func remove(_ e: Extension) {
        if config.widgets.contains(e.id) { move("w:" + e.id, to: .out) }
        try? FileManager.default.trashItem(at: dir.appendingPathComponent("extensions/\(e.id)"), resultingItemURL: nil); redraw()
    }
    /// Copies a look or palette from the store if it is not here yet, then uses it.
    func use(look n: String) { fetch("looks/\(n).toml"); set(.bar, "look", n) }
    func use(palette n: String) { if n != "wallpaper" { fetch("palettes/\(n).json") }; set(.theme, "source", n) }
    private func fetch(_ p: String) { Store.fetch(p, into: dir) }
    func names(_ folder: String, _ ext: String) -> [String] {
        Set([dir, store].flatMap { ((try? FileManager.default.contentsOfDirectory(atPath: $0.appendingPathComponent(folder).path)) ?? []).filter { $0.hasSuffix(".\(ext)") }.map { String($0.dropLast(ext.count + 1)) } }).sorted()
    }
    func found(_ p: String) -> URL { let own = dir.appendingPathComponent(p); return FileManager.default.fileExists(atPath: own.path) ? own : store.appendingPathComponent(p) }

    func raymarch(_ on: Bool) {
        if !on { Raymarch.disconnect(store: store); objectWillChange.send(); return }
        let bar = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("dbar.app/Contents/MacOS/dbar").path
        do { try Raymarch.connect(store: store, bar: bar, looks: names("looks", "toml"), palettes: names("palettes", "json")) } catch { note = "Could not add the commands: \(error.localizedDescription)" }
        objectWillChange.send()
    }

    // MARK: wallpaper
    @Published var working: String?
    @Published var picked: URL?                       // the picture being looked at, before it is applied
    @Published private(set) var pickedColours: Data?
    func pick(_ u: URL) {
        picked = u; pickedColours = nil
        run("/bin/sh", ["-c", config.str("wallpaper", "preview"), "dbar", u.path]) { [weak self] d in if self?.picked == u, !d.isEmpty { self?.pickedColours = d } }
    }
    func apply(wallpaper u: URL) {
        let command = config.str("wallpaper", "command")
        if command.isEmpty { for s in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(u, for: s) }; return }
        shell(command + " \"$1\"", u.path, "Applying \(u.lastPathComponent)…")
    }
    func shell(_ c: String, _ arg: String = "", _ what: String) {
        working = what
        run("/bin/sh", ["-c", c, "dbar", arg]) { [weak self] _ in self?.working = nil; self?.redraw() }
    }

    static func about(_ n: String, _ c: Config) -> (name: String, icon: String) {
        let known = ["clock": ("Clock", "clock"), "workspaces": ("Workspaces", "square.grid.3x1.below.line.grid.1x2"), "music": ("Music", "music.note"), "tray": ("App icons", "menubar.arrow.up.rectangle"), "brightness": ("Brightness", "sun.max"),
                     "volume": ("Volume", "speaker.wave.2"), "wifi": ("Wi-Fi", "wifi"), "bluetooth": ("Bluetooth", "bluetooth"), "battery": ("Battery", "battery.75percent"), "control": ("Control center", "switch.2"), "app": ("Active app", "macwindow"), "privacy": ("Mic and camera", "mic"), "spacer": ("Space", "arrow.left.and.right"), "text": ("Text", "textformat")]
        if let k = known[n] { return k }
        if let t = c.own(n, "type") as? String, let k = known[t] { return (k.0 + " " + (n.split(separator: "-").last.map(String.init) ?? ""), k.1) }
        if let e = Extension.installed(n, c.dir) { return (e.name, e.icon) }
        return (n, c.own(n, "icon") as? String ?? "terminal")
    }
}
