import Foundation

/// Anything that can be added or switched on, whether it lives in the bar or in the launcher. One list, one way to handle it.
struct AddOn: Identifiable {
    enum Kind {
        case bar(Extension)
        case shelf
        /// A part the launcher brings along.
        case launcher(String)
        /// The person's own command: in the launcher's settings file, or a file of its own.
        case script(String)
        case file(String, URL)
        /// Kalon's commands inside the launcher.
        case barCommands
        /// One more for each of its settings.
        case barSettings
    }
    let id: String, kind: Kind, name: String, icon: String, about: String
    var words = ""
    init(_ ext: Extension) {
        self.init(id: "bar." + ext.id, kind: .bar(ext), name: ext.name, icon: ext.icon, about: ext.about)
    }
    fileprivate init(id: String, kind: Kind, name: String, icon: String, about: String, words: String = "") {
        self.id = id
        self.kind = kind
        self.name = name
        self.icon = icon
        self.about = about
        self.words = words
    }
}

extension SettingsModel {
    /// Everything that is here, by name.
    var addOns: [AddOn] {
        var list = Extension.list(dir.appendingPathComponent("extensions")).map(AddOn.init)
        list.append(
            AddOn(id: "shelf", kind: .shelf, name: "Notch shelf", icon: "tray", about: "Drag a file to the notch and it waits there.", words: "files drop"))
        if LauncherApp.installed {
            list.append(
                AddOn(
                    id: "bar-commands", kind: .barCommands, name: "Kalon commands", icon: "menubar.rectangle",
                    about: "What Kalon can do, as commands: Night Shift, sound, panels, look and more.", words: "bar control"))
            list.append(
                AddOn(
                    id: "bar-settings", kind: .barSettings, name: "Kalon settings as commands", icon: "slider.horizontal.3",
                    about: "A command of its own for every setting of Kalon. That makes the launcher's list long. "
                        + "The command “Kalon” changes any setting without this.", words: "bar options search"))
            list += launcher.features.map { id in
                let about = launcher.about(id)
                return AddOn(id: "launcher." + id, kind: .launcher(id), name: about.name, icon: about.icon, about: about.about, words: about.words)
            }
            list += launcher.section(["scripts"]).compactMap { id, value in
                (value as? Table).map {
                    AddOn(
                        id: "script." + id, kind: .script(id), name: $0["name"] as? String ?? Launcher.title(id), icon: $0["symbol"] as? String ?? "terminal",
                        about: $0["description"] as? String ?? "Your own command.", words: "script command")
                }
            }
            list += Launcher.files.filter { !$0.id.hasPrefix("kalon-") }.map {
                AddOn(
                    id: "file." + $0.id, kind: .file($0.id, $0.file), name: $0.name, icon: $0.symbol, about: $0.about.isEmpty ? "Your own command." : $0.about,
                    words: "script command lua")
            }
        }
        return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// What the store has and this Mac does not.
    var moreAddOns: [AddOn] {
        let have = Set(Extension.list(dir.appendingPathComponent("extensions")).map(\.id))
        return Extension.list(store.appendingPathComponent("extensions")).filter { !have.contains($0.id) }.map(AddOn.init)
    }

    // MARK: in the bar, in the control center, or both
    static let inBar = "Bar", inControl = "Control Center", inLauncher = "Launcher"
    /// Where it shows up. One that is off says where it would go.
    func places(of one: AddOn) -> [String] {
        switch one.kind {
        case .bar(let ext):
            let now = (isInBar(ext.id) ? [Self.inBar] : []) + (isInControl(ext.id) ? [Self.inControl] : [])
            return !now.isEmpty ? now : [ext.place == .control ? Self.inControl : Self.inBar]
        case .shelf: return [Self.inBar]
        default: return [Self.inLauncher]
        }
    }
    func isInBar(_ id: String) -> Bool { placed.contains(id) }
    func isInControl(_ id: String) -> Bool { config.inControl.contains { $0.id == id } }
    /// Where its author suggests.
    func show(_ ext: Extension) { show(ext.id, inBar: ext.place == .bar, inControl: ext.place == .control) }
    /// Both places in one step, so that one Undo takes it back. In the bar it goes to the end of the first that is on, and out of all of them.
    func show(_ id: String, inBar: Bool, inControl: Bool) {
        edit(["show", UUID().uuidString]) { text in
            var text = text
            if inBar != isInBar(id) {
                let bars = inBar ? [config.barsOn.first ?? config].compactMap { $0 } : config.bars.filter { $0.widgets.contains(id) }
                for bar in bars { if let new = Self.arranged(lanes(of: bar), "w:" + id, to: inBar ? .end("right") : .out) { text = Self.text(text, with: new, in: bar) } }
            }
            if inControl != isInControl(id) {
                let list = config.list("control", "shortcuts").filter { $0 != id } + (inControl ? [id] : [])
                let usual = SettingsList.of("control").first { $0.key == "shortcuts" }?.fallback as? [Any] ?? []
                text = TomlEdit.set(text, ["control"], "shortcuts", list == usual.compactMap { $0 as? String } ? nil : list as [Any])
            }
            return text
        }
    }

    func isOn(_ one: AddOn) -> Bool {
        switch one.kind {
        case .bar(let ext): isInBar(ext.id) || isInControl(ext.id)
        case .shelf: config.flag("shelf", "enabled")
        case .barCommands: LauncherCommands.connected(store)
        case .barSettings: LauncherCommands.connected(store) && config.flag("launcher", "bar_settings")
        case .launcher(let id): launcher.section(["extensions", id])["enabled"] as? Bool ?? false
        case .script(let id): !launcher.has("script:" + id, in: ["commands", "disabled"])
        case .file(let id, _): !launcher.has("script:lua:" + id, in: ["commands", "disabled"])
        }
    }
    func turn(_ one: AddOn, on: Bool) {
        switch one.kind {
        case .bar(let ext): on ? show(ext) : show(ext.id, inBar: false, inControl: false)
        case .shelf: set(.shelf, "enabled", on)
        case .barCommands: launcherCommands(on)
        case .barSettings:
            set(.pair, "bar_settings", on)
            if on || LauncherCommands.connected(store) { launcherCommands(true) }
        case .launcher(let id): setLauncher(["extensions", id], "enabled", on)
        case .script(let id): launcherList(["commands", "disabled"], "script:" + id, !on)
        case .file(let id, _): launcherList(["commands", "disabled"], "script:lua:" + id, !on)
        }
    }

    // MARK: the person's own commands
    /// A small one that works, to change into whatever is wanted.
    func newCommand() {
        var n = 1
        while launcher.table.get(["scripts", "command-\(n)"]) != nil { n += 1 }
        let id = "command-\(n)"
        setLauncher(["scripts"], id, ["name": "My command \(n)", "run": "echo Hello", "output": "show"] as Table) { [weak self] in
            if $0 { self?.open("extensions.script." + id) }
        }
    }
    func deleteCommand(_ id: String) {
        open("extensions")
        setLauncher(["scripts"], id, nil)
    }
}
