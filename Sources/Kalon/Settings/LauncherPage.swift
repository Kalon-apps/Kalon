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
            case "search": SettingGroups(m: m, groups: sections, opens: 1)
            case "shortcuts":
                Shortcuts(m: m)
                SettingGroups(m: m, groups: sections, opens: 0)
            case "commands": Commands(m: m)
            case "more":
                SettingGroups(m: m, groups: sections)
                More(m: m)
            default:
                SettingGroups(m: m, groups: m.groups(SettingsList.of("launcher"), .pair) + sections, opens: 1)
            }
        } else {
            missing
        }
    }
    static func groupID(_ name: String, taken: Set<String>) -> String {
        let plain = String(name.trimmingCharacters(in: .whitespaces).lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.filter { $0.isASCII })
        let id = plain.contains { $0 != "-" } ? plain : "links"  // no letter left, as with a name in another script
        var free = id, number = 1
        while taken.contains(free) { (number, free) = (number + 1, "\(id)-\(number + 1)") }
        return free
    }
    private var sections: [SettingGroup] {
        let hide = m.launcherPart == "look" ? taken : m.launcherPart == "search" ? ["hotkey"] : []
        return m.launcher.sections(m.launcherPart).flatMap { path in m.groups(m.launcher.settings(path).filter { !hide.contains($0.key) }, .launcher(path)) }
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
                // A plain field, bound as it is typed: a click on the button does not end the typing.
                TextField("", text: $name).textFieldStyle(.plain).padding(.horizontal, 9).frame(width: 180, height: 28)
                    .background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7)).onSubmit(add)
                Button("New group of links", action: add).disabled(blank)
            }
        }
        private var blank: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty }
        private func add() {
            guard !blank else { return }
            let id = LauncherPage.groupID(name, taken: Set(m.launcher.section(["link_groups"]).keys))
            m.setLauncher(["link_groups", id], "Example", "https://example.com")
            name = ""
        }
    }
}
