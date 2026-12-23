import Foundation

/// Adding, changing and taking away whole bars. Each is one step for Undo.
extension SettingsModel {
    /// At an edge where no bar is, with something in it that shows at once.
    func addBar() {
        let used = config.bars.filter { $0.flag("bar", "enabled") }.map { $0.str("bar", "position") }
        let edge = ["left", "bottom", "right", "top"].first { !used.contains($0) } ?? "left"
        let useful = ["workspaces", "clock", "control", "notifications", "session"]
        let new = useful.filter(available.contains)
        let two = Array((new + useful.filter { !new.contains($0) }).prefix(2))
        let name = unusedName(edge + "-bar")
        make(name, ["position": edge, "left": [two[0]], "right": [two[1]]])
    }
    /// The same bar again, with groups of its own, so nothing that is moved in one is moved in the other. It stands beside the first until
    /// it is moved, and stays there when the first one is.
    func duplicateBar(_ name: String) {
        guard let bar = config.bar(name) else { return }
        var own = config.user.get(Bars.section(name)) as? Table ?? [:]
        var groups: [String: Table] = [:]
        for side in Self.sides {
            own[side] = (bar.root.get(["bar", side]) as? [Any] ?? []).map { entry -> Any in
                guard let group = entry as? String, let table = config.root.get(["group", group]) as? Table, table["widgets"] != nil else { return entry }
                let copy = unusedGroup(group + "-copy")
                groups[copy] = table
                return copy
            }
        }
        own["position"] = bar.str("bar", "position")
        let known = Set(SettingsList.of("bars").map(\.key))
        make(unusedName(name + "-copy"), own.filter { known.contains($0.key) }, groups)
    }
    private func make(_ name: String, _ own: Table, _ groups: [String: Table] = [:]) {
        let parts = [(Bars.section(name), own)] + groups.sorted { $0.key < $1.key }.map { (["group", $0.key], $0.value) }
        edit(["bars", UUID().uuidString]) { text in
            parts.reduce(text) { text, part in part.1.keys.sorted().reduce(text) { TomlEdit.set($0, part.0, $1, part.1[$1]) } }
        }
        if config.names.contains(name) { picked = name }
    }
    private func unusedName(_ wish: String) -> String { Self.unused(wish, in: Set(config.names)) }

    /// The main bar keeps its name, because the others take from it what they do not say.
    func renameBar(_ old: String, _ typed: String) {
        let new = typed.trimmingCharacters(in: .whitespaces)
        guard old != Config.main, new != old, new != Bars.title(old) else { return }
        if let wrong = Bars.problem(new, Table()) { return note = wrong + "." }
        if config.names.contains(where: { $0.lowercased() == new.lowercased() && $0 != old }) { return note = "There is a bar called “\(new)” already." }
        edit(["bars", UUID().uuidString]) { TomlEdit.rename($0, Bars.section(old), to: new) }
        if config.names.contains(new) { picked = new }
    }
    /// Sets or takes out one setting. A bar stays, also when the last thing that was written about it goes.
    static func put(_ text: String, _ path: [String], _ key: String, _ value: Any?) -> String {
        let new = TomlEdit.set(text, path, key, value)
        guard path[0] == "bars", value == nil, let table = try? Toml.parse(new), table.get(path) == nil else { return new }
        return TomlEdit.set(new, path, "enabled", true)
    }
    func switchBar(_ name: String, on: Bool) { set(.bar(called: name), "enabled", on ? nil : false) }
    func deleteBar(_ name: String) {
        guard name != Config.main else { return }
        edit(["bars", UUID().uuidString]) { TomlEdit.remove($0, Bars.section(name)) }
    }

    /// Moves a widget or a group from the picked bar, or from nowhere, to the end of another one.
    func send(_ item: String, to name: String) {
        guard name != picked, let other = config.bar(name) else { return }
        let here = lanes()
        let bare = String(item.dropFirst(2))
        let moved = here.values.joined().first { $0.id == item } ?? Entry(group: nil, widgets: [bare])
        guard let left = Self.arranged(here, item, to: .out), var there = Self.arranged(lanes(of: other), item, to: .out) else { return }
        there["right"]!.append(moved)
        edit(["layout", UUID().uuidString]) { Self.text(Self.text($0, with: left, in: shown), with: there, in: other) }
    }
}
