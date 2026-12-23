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
    /// The same bar again. It stands beside the first until it is moved.
    func duplicateBar(_ name: String) {
        guard let bar = config.bar(name) else { return }
        var own = config.user.get(Bars.section(name)) as? Table ?? [:]
        for side in Self.sides { own[side] = bar.root.get(["bar", side]) }
        let known = Set(SettingsList.of("bars").map(\.key))
        make(unusedName(name + "-copy"), own.filter { known.contains($0.key) })
    }
    private func make(_ name: String, _ own: Table) {
        edit(["bars", UUID().uuidString]) { text in own.keys.sorted().reduce(text) { TomlEdit.set($0, Bars.section(name), $1, own[$1]) } }
        if config.names.contains(name) { picked = name }
    }
    private func unusedName(_ wish: String) -> String {
        (1...).lazy.map { $0 == 1 ? wish : "\(wish)-\($0)" }.first { !config.names.contains($0) }!
    }

    /// The main bar keeps its name, because the others take from it what they do not say.
    func renameBar(_ old: String, _ typed: String) {
        let new = typed.trimmingCharacters(in: .whitespaces)
        guard old != Config.main, new != old, new != Bars.title(old) else { return }
        if let wrong = Bars.problem(new, Table()) { return note = wrong + "." }
        if config.names.contains(where: { $0.lowercased() == new.lowercased() && $0 != old }) { return note = "There is a bar called “\(new)” already." }
        edit(["bars", UUID().uuidString]) { TomlEdit.rename($0, Bars.section(old), to: new) }
        if config.names.contains(new) { picked = new }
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
