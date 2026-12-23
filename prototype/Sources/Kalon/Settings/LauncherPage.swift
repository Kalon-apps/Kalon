import SwiftUI

extension SettingsModel {
    /// One change to the launcher's file. The launcher is asked whether it likes the result; if not, the old text comes back.
    func setLauncher(_ path: [String], _ key: String, _ value: Any?, then done: @escaping (Bool) -> Void = { _ in }) {
        // One of the person's own commands: what is left empty is left out.
        let value = path.first == "scripts" && value as? String == "" ? nil : value
        changeLauncher([Launcher.Change(path: path + [key], value: value)], then: done)
    }
    /// Changes that belong together: written at once, and one step for Undo.
    func changeLauncher(_ changes: [Launcher.Change], undoing: Bool = false, then done: @escaping (Bool) -> Void = { _ in }) {
        launcher.read()
        let before = changes.map { Launcher.Change(path: $0.path, value: launcher.table.get($0.path)) }
        let old = launcher.text
        let new = changes.reduce(old) { TomlEdit.set($0, Array($1.path.dropLast()), $1.path.last!, $1.value) }
        guard !old.isEmpty, new != old else {
            done(false)
            return
        }
        do { try launcher.write(new) } catch {
            note = error.localizedDescription
            done(false)
            return
        }
        objectWillChange.send()
        Launcher.complaint { [weak self] complaint in
            guard let self else { return }
            if let complaint {
                launcher.read()
                if launcher.text == new { try? launcher.write(old) }
                note = complaint.isEmpty ? "The launcher did not accept that, so nothing was changed." : "Nothing was changed. \(complaint)."
                objectWillChange.send()
            } else if !undoing {
                remember(.launcher(before))
            }
            done(complaint == nil)
        }
    }
    /// Reads its file again, and the first time asks it for everything it knows.
    func meetLauncher() {
        guard LauncherApp.installed else { return }
        launcher.read()
        objectWillChange.send()
        if launcher.start.isEmpty { launcher.learn { [weak self] in self?.objectWillChange.send() } }
    }
    /// Puts something into one of the launcher's lists, or takes it out.
    func launcherList(_ path: [String], _ item: String, _ on: Bool) {
        launcher.read()
        let list = launcher.list(path).filter { $0 != item } + (on ? [item] : [])
        setLauncher(Array(path.dropLast()), path.last!, list as [Any])
    }
    /// A shortcut or a name of a command. Cleared, it leaves the file, unless the launcher would then fall back on one of its own.
    func setLauncherWord(_ path: [String], _ key: String, _ text: String) {
        let words = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var value: Any? = text
        if text.isEmpty, launcher.start.get(path + [key]) == nil { value = nil }
        if path.first == "aliases", words.count > 1 { value = words as [Any] }
        setLauncher(path, key, value)
    }
}

/// Every setting of the launcher, by subject. What it can do is on the Extensions page, together with the extensions of the bar.
struct LauncherPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        if LauncherApp.installed {
            Segments(options: Launcher.parts, value: m.launcherPart) { m.launcherPart = $0 }
            switch m.launcherPart {
            case Launcher.shown: LauncherShows(m: m)
            case "search": sections
            case "shortcuts":
                Shortcuts(m: m)
                sections
            case "commands": Commands(m: m)
            case "more":
                sections
                More(m: m)
            default:
                Card(title: "Together with the bar") { SettingRows(m: m, list: SettingsList.of("launcher").filter { $0.key.hasPrefix("match_") }, t: .pair) }
                sections
            }
        } else {
            missing
        }
    }
    private var sections: some View {
        ForEach(m.launcher.sections(m.launcherPart), id: \.self) { path in
            LauncherSettings(m: m, path: path, hide: m.launcherPart == "look" ? taken : m.launcherPart == "search" ? ["hotkey"] : [])
        }
    }
    /// What the bar decides, when the launcher follows it.
    private var taken: Set<String> {
        func on(_ key: String) -> Bool { m.config.root.get(["launcher", key]) as? Bool ?? false }
        return Set(on("match_colors") ? Launcher.match.map(\.0) : []).union(on("match_shape") ? Launcher.shape : [])
    }
    private var missing: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("The launcher is optional").font(.system(size: 15, weight: .semibold))
                Text(
                    "Kalon works fully without it. When \(LauncherApp.name) is installed and was opened once, you can set it up here, give it the bar's colours "
                        + "and control the bar from it."
                )
                .foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                if let link = LauncherApp.link { Button("See \(LauncherApp.name)") { NSWorkspace.shared.open(link) } }
            }.padding(18)
        }
    }

    private struct Shortcuts: View {
        @ObservedObject var m: SettingsModel
        var body: some View {
            Card(title: "Open the launcher") { SettingRows(m: m, list: m.launcher.settings([]).filter { $0.key == "hotkey" }, t: .launcher([])) }
            let all = m.launcher.commands
            let set = Set(m.launcher.pairs(["hotkeys", "commands"]).filter { !$0.value.isEmpty }.map(\.name))
            Card(title: "Commands that work anywhere") {
                ForEach(all.filter { set.contains($0.id) }) { command in
                    CommandRow(command, m, named: true) {
                        ShortcutControl(value: m.launcher.word(["hotkeys", "commands"], command.id)) {
                            m.setLauncherWord(["hotkeys", "commands"], command.id, $0)
                        }
                    }
                }
                HStack {
                    Text("Give another command a shortcut").foregroundStyle(ink("on_surface_variant"))
                    Spacer()
                    Button("Choose…") { m.launcherPart = "commands" }
                }.padding(14)
            }
            PairsCard(
                m: m, title: "Apps that open from anywhere", about: "The app's name as the launcher shows it, and its keys.", path: ["hotkeys", "apps"],
                name: "App",
                keys: true)
        }
    }

    private struct Commands: View {
        @ObservedObject var m: SettingsModel
        var body: some View {
            let all = Dictionary(grouping: m.launcher.commands, by: \.owner)
            Text("Give a command keys or a short name, change its symbol, or switch it off.").foregroundStyle(ink("on_surface_variant"))
            ForEach([Launcher.yours, Launcher.itself] + m.launcher.features, id: \.self) { owner in
                if let list = all[owner] {
                    CommandsCard(
                        m: m, title: owner == Launcher.yours ? "Your own" : owner == Launcher.itself ? "This Mac" : m.launcher.about(owner).name, list: list)
                }
            }
            HiddenCard(m: m)
        }
    }

    private struct More: View {
        @ObservedObject var m: SettingsModel
        @State private var name = ""
        var body: some View {
            PairsCard(
                m: m, title: "Short names of apps", about: "Type the short name to find the app. Several with commas.", path: ["aliases", "apps"], name: "App",
                value: "Short name")
            PairsCard(
                m: m, title: "Shortcuts shown beside apps", about: "Only a reminder of keys that another program handles.", path: ["apps", "shortcuts"],
                name: "App",
                value: "Keys, such as ⌥ W")
            ForEach(m.launcher.section(["link_groups"]).keys.sorted(), id: \.self) { group in
                PairsCard(
                    m: m, title: "Links: " + Launcher.title(group), about: "Found together as one command.", path: ["link_groups", group], name: "Title",
                    value: "https://…")
            }
            HStack {
                Entry(value: name, width: 180) { name = $0 }
                Button("New group of links") {
                    let id = String(name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.filter { $0.isASCII })
                    guard !id.isEmpty else { return }
                    m.setLauncher(["link_groups", id], "Example", "https://example.com")
                    name = ""
                }
            }
        }
    }
}

/// One section of the launcher's file: the everyday settings under their titles, and the rest behind one button.
struct LauncherSettings: View {
    @ObservedObject var m: SettingsModel
    let path: [String]
    var hide: Set<String> = [], title = "", all = false
    /// Nothing here is for every day, so all of it waits behind the button.
    var folded = false
    @AppStorage("everything") private var everything = false
    var body: some View {
        let list = m.launcher.settings(path).filter { !hide.contains($0.key) }
        let own = list.filter { !$0.section.isEmpty || all }
        let rest = list.filter { $0.section.isEmpty && !all }
        ForEach(own.map(\.section).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { section in
            Card(title: section.isEmpty ? title : section) { SettingRows(m: m, list: own.filter { $0.section == section }, t: .launcher(path)) }
        }
        if own.isEmpty, !folded {
            if !rest.isEmpty {
                Card(title: path.first == "keybinds" ? "Inside the launcher" : Launcher.title(path.last ?? "")) {
                    SettingRows(m: m, list: rest, t: .launcher(path))
                }
            }
        } else if !rest.isEmpty {
            if everything { Card(title: "Everything else") { SettingRows(m: m, list: rest, t: .launcher(path)) } }
            EverythingButton(more: everything ? 0 : rest.count)
        }
    }
}
