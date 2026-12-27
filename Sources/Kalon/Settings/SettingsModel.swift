import SwiftUI

/// Where a setting is being edited.
enum Target: Hashable {
    case bar
    /// One more bar.
    case bars(String)
    case style, panel, control, calendar, weather, notifications, popups, shelf, picker, theme, wallpaper, pair
    case launcher([String])
    /// The kinds of rows in the launcher's list.
    case shows
    case group(String)
    case widget(String)
    case state(String, String)
    var path: [String] {
        switch self {
        case .bar: ["bar"]
        case .bars(let name): Bars.section(name)
        case .style: ["style"]
        case .panel: ["panel"]
        case .control: ["control"]
        case .calendar: ["calendar"]
        case .weather: ["weather"]
        case .notifications: ["notifications"]
        case .popups: ["popups"]
        case .shelf: ["shelf"]
        case .picker: ["picker"]
        case .theme: ["theme"]
        case .wallpaper: ["wallpaper"]
        case .pair: ["launcher"]
        case .launcher(let p): ["launcher"] + p
        case .shows: ["launcher", "shows"]
        case .group(let g): ["group", g]
        case .widget(let w): ["widget", w]
        case .state(let w, let s): ["widget", w, s]
        }
    }
    static func bar(called name: String) -> Target { name == Config.main ? .bar : .bars(name) }
    var isBar: Bool {
        switch self {
        case .bar, .bars: true
        default: false
        }
    }
    /// Whether it is set in the launcher's file and not in the bar's.
    var isLauncher: Bool {
        switch self {
        case .launcher, .shows: true
        default: false
        }
    }
}

/// The user's file, open for editing. Every change is made on the text as it is on disk at that moment, so an edit in another
/// program is never lost. The bar notices the change and redraws.
final class SettingsModel: ObservableObject {
    let file: SettingsFile
    @Published private(set) var config: Config
    @Published private(set) var problem: String?
    /// The bar the pages are about. With one bar that is always the main one.
    @Published var picked = Config.main { didSet { shown = config.bar(picked) ?? config } }
    /// The settings as they are for that bar.
    private(set) var shown: Config
    var bar: Target { .bar(called: picked) }
    var hasSeveralBars: Bool { config.names.count > 1 }
    /// The first other bar that has this widget.
    func alsoIn(_ w: String) -> String? {
        config.bars.first { $0.name != picked && $0.widgets.contains(w) }.map { "the " + Bars.fullTitle($0.name).lowercased() }
    }
    /// The picked bar in the middle of a sentence.
    var wordsForBar: String { hasSeveralBars ? "the " + Bars.fullTitle(picked).lowercased() : "the bar" }
    @Published var page = "bar"
    /// The widget or group being changed, such as "widget.clock". nil shows the whole bar.
    @Published var widget: String?
    /// The extension being looked at, such as "launcher.clipboard". nil shows the whole list.
    @Published var addOn: String?
    /// Something worth telling. Long enough on screen to read it, and then it goes.
    @Published var note: String? {
        didSet {
            noteEnds?.cancel()
            guard let note else { return }
            let work = DispatchWorkItem { [weak self] in self?.note = nil }
            noteEnds = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(5, Double(note.count) / 12), execute: work)
        }
    }
    private var noteEnds: DispatchWorkItem?
    @Published var query = ""
    @Published var searching = 0  // goes up when ⌘F is pressed
    /// The groups the person has opened or closed. Every start of the app is calm again.
    @Published var folds: [String: Bool] = [:]
    /// The kind of workspaces being changed, such as "empty". Without one it is the widget as a whole.
    @Published var kind = ""
    @Published var lookPart = "bar"
    @Published var colorsPart = "colours"
    @Published var launcherPart = Launcher.shown
    /// The desktop being saved: "" for a new one, a name for one being updated.
    @Published var savingDesktop: String?
    let launcher = Launcher()
    enum Step {
        case file(before: String, after: String)
        case launcher([Launcher.Change])
        /// The desktop before this one is kept by itself.
        case desktop
    }
    func rememberSwitch() {
        history = []
        remember(.desktop)
    }
    func remember(_ step: Step) {
        history.append(step)
        if history.count > 100 { history.removeFirst() }
        lastEdit = nil
    }
    @objc func startSearch() { searching += 1 }
    private var text = "", history: [Step] = [], lastEdit: (path: [String], at: Date)?, watch: FileWatch?
    var dir: URL { config.dir }
    var store = Shelf.folder

    init(file: URL) {
        self.file = SettingsFile(file)
        let empty = Config(user: [:], dir: file.deletingLastPathComponent())
        (config, shown) = (empty, empty)
        read()
        watchFiles()
        DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) {
            [weak self] _ in self?.redraw()
        }
    }
    /// A file that cannot be read keeps the last good settings on screen and says so.
    func read() {
        do {
            text = try file.read()
            config = Config(user: try Toml(text), dir: dir)
            if !config.names.contains(picked) { picked = Config.main } else { shown = config.bar(picked) ?? config }
            problem = config.problems.first
        } catch { problem = (error as? TomlError).map { "Line \($0.line) of the settings file: \($0.message)" } ?? error.localizedDescription }
        Skin.use(config)
        seen = onDisk
    }
    /// What was last read. The watch also hears about Kalon's own changes, and those are on screen already.
    private var seen: [Data?] = []
    private var onDisk: [Data?] { [file.url, Theme.file(config), config.lookFile].map { try? Data(contentsOf: $0) } }
    func redraw() {
        read()
        objectWillChange.send()
    }

    private func watchFiles() {
        let files = [file.url, Theme.file(config), config.lookFile]
        watch = FileWatch(files + files.map { $0.deletingLastPathComponent() }) { [weak self] in
            guard let self else { return }
            if let now = try? file.read(), now != text {  // changed by someone else: older steps no longer fit
                history.removeAll { if case .file = $0 { true } else { false } }
                lastEdit = nil
            }
            if onDisk != seen { redraw() }
            watchFiles()
        }
    }

    // MARK: reading
    func own(_ t: Target, _ k: String) -> Any? {
        if case .launcher(let p) = t { return launcher.table.get(p + [k]) }
        if t == .shows { return showsInLauncher(k) }
        return config.user.get(t.path + [k])
    }
    /// What applies when this place does not set it itself.
    func inherited(_ t: Target, _ s: Setting) -> Any? {
        let k = s.key
        switch t {
        case .widget(let w):
            if let v = config.base.get(t.path + [k]) { return v }
            if let g = shown.groupOf[w], !Config.boxOnly.contains(k), let v = config.root.get(["group", g, k]) { return v }
            if s.type == "action" { return WidgetKinds.find(config.type(w)).clicks[k] }
            return (Config.notShared.contains(k) && shown.groupOf[w] != nil ? nil : config.root.get(["style", k])) ?? s.fallback
        case .state(let w, let st):
            return config.base.get(t.path + [k]) ?? (k == "width" ? config.root.get(["widget", w, k]) : shown.style(w, k, st)) ?? s.fallback
        case .group:
            if let v = config.base.get(t.path + [k]) { return v }
            return ["padding", "margin", "gap", "separator"].contains(k) ? nil : config.root.get(["style", k]) ?? s.fallback
        case .launcher, .shows: return s.fallback
        case .bars: return config.root.get(["bar", k]) ?? s.fallback
        default: return config.base.get(t.path + [k]) ?? s.fallback
        }
    }

    // MARK: writing
    func set(_ t: Target, _ k: String, _ v: Any?) {
        if case .launcher(let p) = t {
            setLauncher(p, k, v)
            return
        }
        if t == .shows {
            showInLauncher(k, v as? Bool)
            return
        }
        edit(t.path + [k]) { Self.put($0, t.path, k, v) }
    }
    func edit(_ path: [String], _ change: (String) -> String) {
        do {
            let old = try file.read()
            _ = try Toml.parse(old)  // a broken file is for its owner to mend first
            let new = change(old)
            guard new != old else { return }
            _ = try Toml.parse(new)  // and never one of our own making
            try file.write(new, over: old)
            if lastEdit?.path == path, Date().timeIntervalSince(lastEdit!.at) < 1, case .file(let first, _)? = history.last {
                history[history.count - 1] = .file(before: first, after: new)  // a whole drag is one undo step
            } else {
                remember(.file(before: old, after: new))
            }
            lastEdit = (path, Date())
            read()
        } catch { complain(error) }
    }
    func complain(_ error: Error) {
        note =
            (error as? TomlError).map { "Nothing was changed. Line \($0.line) of the settings file has a mistake: \($0.message)." }
            ?? error.localizedDescription
    }
    var bars: SavedBars { SavedBars(file) }
    /// One step for Undo, as far as the settings file goes.
    func bars(_ change: (SavedBars) throws -> Void) {
        do {
            let old = try file.read()
            try change(bars)
            let new = try file.read()
            if new != old { remember(.file(before: old, after: new)) }
            read()
        } catch { complain(error) }
    }
    var canUndo: Bool { !history.isEmpty }
    @objc func undo() {
        switch history.popLast() {
        case .file(let before, let after):
            do { try file.write(before, over: after) } catch { complain(error) }
            lastEdit = nil
            read()
        case .launcher(let before): changeLauncher(before, undoing: true)
        case .desktop:
            do { try desktops.goBack() } catch { complain(error) }
            read()
        case nil: break
        }
    }

    // MARK: layout
    struct Entry: Identifiable, Equatable {
        var group: String?
        var widgets: [String]
        var id: String { group.map { "g:" + $0 } ?? "w:" + (widgets.first ?? "") }
    }
    static let sides = ["left", "center", "right"]
    func lanes() -> [String: [Entry]] { lanes(of: shown) }
    /// A group without a name gets one here, and in the file once something is moved. No two bars use the same, or one would lose its widgets.
    func lanes(of bar: Config) -> [String: [Entry]] {
        var used = Set((config.root["group"] as? Table ?? [:]).keys)
        func lanes(_ bar: Config) -> [String: [Entry]] {
            Self.sides.reduce(into: [:]) { out, side in
                out[side] = bar.groups(side).map { g in
                    if g.name != nil || g.widgets.count == 1 { return Entry(group: g.name, widgets: g.widgets) }
                    let name = Self.unused("group-1", in: used)
                    used.insert(name)
                    return Entry(group: name, widgets: g.widgets)
                }
            }
        }
        for other in config.bars.prefix(while: { $0.name != bar.name }) { _ = lanes(other) }
        return lanes(bar)
    }
    /// A name that is free: the wish, or the wish with the next number behind it.
    static func unused(_ wish: String, in used: Set<String>) -> String {
        let end = wish.range(of: "-[0-9]+$", options: .regularExpression)
        let start = end.map { String(wish[..<$0.lowerBound]) } ?? wish
        let from = end.flatMap { Int(wish[$0].dropFirst()) } ?? 1
        return ([wish] + (from + 1...from + 1 + used.count).map { "\(start)-\($0)" }).first { !used.contains($0) }!
    }
    /// The names of all groups, also those that are not in the file yet.
    var groupNames: [String] {
        var seen = Set<String>()
        let shown = config.bars.flatMap { bar in
            let l = lanes(of: bar)
            return Self.sides.flatMap { l[$0]!.compactMap(\.group) }
        }
        return shown.filter { seen.insert($0).inserted }
    }
    func unusedGroup(_ wish: String) -> String { Self.unused(wish, in: Set((config.root["group"] as? Table ?? [:]).keys).union(groupNames)) }
    /// What is in some bar, each once, and what is in none.
    var placed: [String] {
        var seen = Set<String>()
        return config.bars.flatMap(\.widgets).filter { seen.insert($0).inserted }
    }
    var available: [String] {
        let placed = Set(placed)
        return addable.filter { !placed.contains($0) }
    }
    /// Everything that could be in the bar, in one fixed order.
    var addable: [String] {
        let custom = (config.user["widget"] as? Table ?? [:]).filter { ($0.value as? Table)?["run"] != nil || ($0.value as? Table)?["type"] != nil }.keys
            .sorted()
        return WidgetKinds.ready + Extension.list(dir.appendingPathComponent("extensions")).map(\.id) + custom
    }
    enum Place: Equatable {
        case before(String)
        case end(String)
        case inGroup(String)
        case out
        case bar(String)
    }  // before an item, at the end of a side, inside a group, not in the bar, in another bar

    /// item is "w:clock" or "g:system".
    func move(_ item: String, to place: Place) {
        if case .bar(let name) = place { return send(item, to: name) }
        if let new = Self.arranged(lanes(), item, to: place) { write(new) }
    }
    /// The bar with one thing somewhere else. nil when it cannot go there.
    static func arranged(_ lanes: [String: [Entry]], _ item: String, to place: Place) -> [String: [Entry]]? {
        var l = lanes
        let name = String(item.dropFirst(2))
        let isGroup = item.hasPrefix("g:")
        if case .before(let t) = place, t == item { return nil }
        if isGroup, case .inGroup = place { return nil }
        var moved = Entry(group: isGroup ? name : nil, widgets: isGroup ? [] : [name])
        for s in sides {
            if isGroup, let i = l[s]!.firstIndex(where: { $0.group == name }) { moved = l[s]!.remove(at: i) }
            if !isGroup {
                l[s] = l[s]!.compactMap { e in
                    var e = e
                    if e.group == nil { return e.widgets == [name] ? nil : e }
                    e.widgets.removeAll { $0 == name }
                    return e
                }
            }
        }
        switch place {
        case .out, .bar: break
        case .end(let s): l[s]!.append(moved)
        case .inGroup(let g): for s in sides { if let i = l[s]!.firstIndex(where: { $0.group == g }) { l[s]![i].widgets.append(name) } }
        case .before(let t):
            let other = String(t.dropFirst(2))
            for s in sides {
                if let i = l[s]!.firstIndex(where: { $0.id == t }) {
                    l[s]!.insert(moved, at: i)
                    break
                }
                if let i = l[s]!.firstIndex(where: { $0.group != nil && $0.widgets.contains(other) }) {
                    guard !isGroup else { return nil }
                    l[s]![i].widgets.insert(name, at: l[s]![i].widgets.firstIndex(of: other)!)
                    break
                }
            }
        }
        return l
    }
    /// Where something would stand if it were let go here. Everything is judged by its middle, so a place never changes back and forth
    /// while the others make room, and the space between two things is as good as the things themselves. nil is nowhere.
    static func place(of item: String, at spot: CGPoint, in lanes: [String: [Entry]], _ frames: [String: CGRect]) -> Place? {
        if let bar = frames.first(where: { $0.key.hasPrefix("bar:") && $0.value.contains(spot) }) { return .bar(String(bar.key.dropFirst(4))) }
        if frames["out"]?.contains(spot) == true { return .out }
        guard frames["lanes"]?.contains(spot) == true else { return nil }
        func far(_ side: String) -> CGFloat { frames["lane:" + side].map { max($0.minX - spot.x, spot.x - $0.maxX, 0) } ?? .infinity }
        let side = sides.min { far($0) < far($1) }!
        let others = lanes[side]!.filter { $0.id != item }
        func above(_ name: String) -> Bool { frames[name].map { spot.y < $0.midY } ?? false }
        if !item.hasPrefix("g:"), let box = others.first(where: { $0.group != nil && frames[$0.id]?.contains(spot) == true }) {
            return box.widgets.map { "w:" + $0 }.first { $0 != item && above($0) }.map(Place.before) ?? .inGroup(box.group!)
        }
        return others.first { above($0.id) }.map { .before($0.id) } ?? .end(side)
    }
    /// A second clock, a gap or a piece of text: as many as you like.
    func add(_ type: String) {
        var n = 1
        let used = config.user["widget"] as? Table ?? [:]
        while used["\(type)-\(n)"] != nil { n += 1 }
        let name = "\(type)-\(n)"
        let left = (shown.root.get(["bar", "left"]) as? [Any] ?? []) + [name]
        edit(["add", name]) { TomlEdit.set(TomlEdit.set($0, ["widget", name], "type", type), bar.path, "left", left) }
        open("widget." + name)
    }
    /// Only for the ones made with add.
    func canDelete(_ w: String) -> Bool { config.user.get(["widget", w, "type"]) != nil }
    func delete(_ w: String) {
        takeOut(w)
        edit(["delete", w]) { TomlEdit.remove($0, ["widget", w]) }
        widget = nil
    }
    /// Out of every bar.
    private func takeOut(_ w: String) {
        for name in config.names {
            if let bar = config.bar(name), bar.widgets.contains(w), let new = Self.arranged(lanes(of: bar), "w:" + w, to: .out) { write(new, in: bar) }
        }
    }
    /// Puts a widget into a new group where it stands.
    func group(_ w: String) {
        var l = lanes()
        let name = unusedGroup("group-1")
        for s in Self.sides { if let i = l[s]!.firstIndex(where: { $0.group == nil && $0.widgets == [w] }) { l[s]![i].group = name } }
        write(l)
    }
    func ungroup(_ g: String) {
        var l = lanes()
        for s in Self.sides { l[s] = l[s]!.flatMap { e in e.group == g ? e.widgets.map { Entry(group: nil, widgets: [$0]) } : [e] } }
        let isElsewhere = config.bars.contains { bar in bar.name != picked && Self.sides.contains { bar.groups($0).contains { $0.name == g } } }
        write(l, removing: isElsewhere ? nil : g)
    }
    private func write(_ l: [String: [Entry]], in bar: Config? = nil, removing: String? = nil) {
        edit(["layout", UUID().uuidString]) { text in
            let t = Self.text(text, with: l, in: bar ?? shown)
            return removing.map { TomlEdit.remove(t, ["group", $0]) } ?? t
        }
    }
    /// The settings with these lanes in that bar. Only what differs is written.
    static func text(_ text: String, with l: [String: [Entry]], in bar: Config) -> String {
        var t = text
        for s in sides {
            let v = l[s]!.map { $0.group ?? $0.widgets[0] }
            let now = bar.root.get(["bar", s]) as? [Any] ?? []  // with the lists in it, which are groups without a name
            if TomlEdit.literal(v) != TomlEdit.literal(now) { t = TomlEdit.set(t, Bars.section(bar.name), s, v as [Any]) }
        }
        for e in l.values.joined() {
            if let g = e.group, e.widgets != (bar.root.get(["group", g, "widgets"]) as? [Any])?.compactMap({ $0 as? String }) {
                t = TomlEdit.set(t, ["group", g], "widgets", e.widgets as [Any])
            }
        }
        return t
    }

    // MARK: extensions, looks and palettes
    func isInstalled(_ ext: Extension) -> Bool { ext.dir.path.hasPrefix(dir.path + "/") }
    /// A newer version in the store.
    func update(for ext: Extension) -> Extension? {
        Extension(store.appendingPathComponent("extensions/\(ext.id)")).flatMap {
            $0.version.compare(ext.version, options: .numeric) == .orderedDescending ? $0 : nil
        }
    }
    /// The person said yes to what this one asks for.
    func accept(_ ext: Extension) {
        ext.approve()
        if isInstalled(ext) {
            DistributedNotificationCenter.default().postNotificationName(.init("kalon.approved"), object: ext.id, userInfo: nil, deliverImmediately: true)
            objectWillChange.send()
            return
        }
        install(ext)
        // The page of extensions does not say which bar is picked, so it is the first that is there.
        if !placed.contains(ext.id), let bar = config.barsOn.first ?? config.bar(Config.main),
            let new = Self.arranged(lanes(of: bar), "w:" + ext.id, to: .end("right"))
        { write(new, in: bar) }
    }
    func install(_ ext: Extension) {
        let files = FileManager.default
        let target = dir.appendingPathComponent("extensions/\(ext.id)")
        let fresh = target.appendingPathExtension("new")
        do {
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? files.removeItem(at: fresh)
            try files.copyItem(at: ext.dir, to: fresh)
            if files.fileExists(atPath: target.path) { try files.trashItem(at: target, resultingItemURL: nil) }  // an edited copy can be found again
            try files.moveItem(at: fresh, to: target)
        } catch { note = "Could not install \(ext.name): \(error.localizedDescription)" }
        redraw()
    }
    func remove(_ ext: Extension) {
        takeOut(ext.id)
        edit(["widget", ext.id]) { TomlEdit.remove($0, ["widget", ext.id]) }  // nobody would know them any more
        ext.forgetApproval()
        try? FileManager.default.trashItem(at: dir.appendingPathComponent("extensions/\(ext.id)"), resultingItemURL: nil)
        redraw()
    }
    /// Copies a look or palette from the store if it is not here yet, then uses it.
    func use(look n: String) {
        fetch("looks/\(n).toml")
        // A look is for all bars. The picked one shows it as it is meant, so what it takes from the main bar has to go as well.
        let own = picked == Config.main ? [] : shaped(Bars.section(picked))
        let mine = shaped(["bar"], ["style"], ["panel"]) + own
        let keeping = config.names.filter { ![Config.main, picked].contains($0) && !shaped(Bars.section($0)).isEmpty }
        edit(["bar", "look"]) { text in
            mine.reduce(TomlEdit.set(text, ["bar"], "look", n)) { Self.put($0, $1.section, $1.key, nil) }
        }
        var told: [String] = []
        if !mine.isEmpty {
            let bars = !hasSeveralBars ? "" : own.isEmpty ? " of the main bar" : own.count == mine.count ? " of \(wordsForBar)" : " of the main bar and \(wordsForBar)"
            told.append("Your own changes to the shape and colours\(bars) were taken out, so that this look shows as it is meant. Undo brings them back.")
        }
        if !keeping.isEmpty {
            let names = keeping.map { "the " + Bars.fullTitle($0).lowercased() }.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
            told.append(names.prefix(1).uppercased() + names.dropFirst() + (keeping.count == 1 ? " keeps its own." : " keep their own."))
        }
        if !told.isEmpty { note = told.joined(separator: " ") }
    }
    /// What the person set themselves in these sections although it is a look's business: anything that some look decides.
    /// Fonts and sizes of text stay theirs.
    private func shaped(_ sections: [String]...) -> [(section: [String], key: String)] {
        let looks = names("looks", "toml").compactMap { try? Toml.parse(String(contentsOf: found("looks/\($0).toml"), encoding: .utf8)) }
        return sections.flatMap { section in
            let decided = Set(looks.flatMap { ($0[section[0] == "bars" ? "bar" : section[0]] as? Table ?? [:]).keys })
            return (config.user.get(section) as? Table ?? [:]).keys.filter { decided.contains($0) && !["font", "size"].contains($0) }.sorted().map { (section, $0) }
        }
    }
    func use(palette n: String) {
        if n != "wallpaper" { fetch("palettes/\(n).json") }
        set(.theme, "source", n)
    }
    private func fetch(_ p: String) { Shelf.take(p, into: dir) }
    func names(_ folder: String, _ ext: String) -> [String] { Shelf.names(folder, ext, in: [dir, store]) }
    func found(_ p: String) -> URL {
        let own = dir.appendingPathComponent(p)
        return FileManager.default.fileExists(atPath: own.path) ? own : store.appendingPathComponent(p)
    }

    func launcherCommands(_ on: Bool) {
        if !on {
            LauncherCommands.disconnect(store: store)
            objectWillChange.send()
            return
        }
        let apps = Bundle.main.bundleURL.deletingLastPathComponent()
        let bar = apps.appendingPathComponent("Kalon.app/Contents/MacOS/kalon").path
        let icon = apps.appendingPathComponent("Kalon Settings.app").path
        let settings = Bundle.main.executablePath ?? bar
        do {
            try LauncherCommands.connect(
                store: store, bar: bar, settings: settings, icon: icon, looks: names("looks", "toml"), palettes: names("palettes", "json"),
                more: (config.flag("launcher", "bar_settings") ? commands(program: settings, icon: icon) : [:]).merging(
                    actionCommands(program: bar, icon: icon, beside: store)
                ) { $1 })
        } catch {
            note = "Could not add the commands: \(error.localizedDescription)"
        }
        objectWillChange.send()
    }

    // MARK: wallpaper
    @Published var working: String?
    @Published var offered: [AppFormat] = []  // formats for more apps, before they are added
    let previews = MixPreviews()
    var mix: ColorMix { ColorMix(config: config) }
    func use(wallpaper picture: URL) {
        do { try ThemeJob.use(wallpaper: picture) } catch { note = error.localizedDescription }
        objectWillChange.send()
    }
    func choose(style: String) {
        let now = ThemeJob.wallpaper
        if let now, mix.own(now) != nil {
            keep(style, for: now)
        } else {
            edit(["theme", "style"]) { TomlEdit.set($0, ["theme"], "style", style) }
        }
    }
    /// This wallpaper keeps its own way, or goes back to the general one (nil).
    func keep(_ style: String?, for picture: URL) {
        edit(["wallpaper", "own_styles", picture.lastPathComponent]) { TomlEdit.set($0, ["wallpaper", "own_styles"], picture.lastPathComponent, style) }
    }
    func favorites(_ t: Target) -> [String] { config.favorites(t.path[0]) }
    func star(_ t: Target, _ name: String) { set(t, "favorites", config.favorites(t.path[0], turning: name)) }
    static func about(_ n: String, _ c: Config) -> (name: String, icon: String) {
        let known = [
            "clock": ("Clock", "clock"), "workspaces": ("Workspaces", "square.grid.3x1.below.line.grid.1x2"), "music": ("Music", "music.note"),
            "tray": ("App icons", "menubar.arrow.up.rectangle"), "brightness": ("Brightness", "sun.max"),
            "volume": ("Volume", "speaker.wave.2"), "wifi": ("Wi-Fi", "wifi"), "bluetooth": ("Bluetooth", "bluetooth"),
            "battery": ("Battery", "battery.75percent"), "control": ("Control center", "switch.2"), "notifications": ("Notifications", "bell"),
            "session": ("Session", "power"), "shelf": ("File shelf", "tray"), "app": ("Active app", "macwindow"), "privacy": ("Mic and camera", "mic"),
            "modes": ("Switched on", "togglepower"),
            "spacer": ("Space", "arrow.left.and.right"), "text": ("Text", "textformat"),
        ]
        if let k = known[n] { return k }
        if let t = c.own(n, "type") as? String, let k = known[t] { return (k.0 + " " + (n.split(separator: "-").last.map(String.init) ?? ""), k.1) }
        if let e = Extension.installed(n, c.dir) { return (e.name, e.icon) }
        return (SettingRow.spoken(n), c.own(n, "icon") as? String ?? "terminal")
    }
}
