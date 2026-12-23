import Foundation

/// One kind of row in the launcher's list, as one switch. Which ones there are stands in Resources/launcher.toml.
struct LauncherRow {
    fileprivate(set) var setting: Setting
    /// The launcher's own switches behind it. The row shows while all of them are on.
    let on: [[String]]
    /// Commands whose ids begin like this can be left out by name.
    let hides: String?
    /// Where its prefix stands in the launcher's file. nil for what is no row, such as the line along the bottom.
    let prefix: [String]?
    init(_ t: Table) {
        on = (t["on"] as? [Any] ?? []).compactMap { ($0 as? String)?.components(separatedBy: ".") }
        hides = t["hides"] as? String
        prefix = (t["prefix"] as? String).map { ["prefix", $0] } ?? (t["commands"] as? String ?? hides).map { ["prefix", "commands", $0] }
        let words = [t["words"] as? String, prefix == nil ? nil : "prefix"].compactMap { $0 }.joined(separator: " ")
        setting = Setting(t.merging(["in": ["launcher.shows"] as [Any], "type": "switch", "words": words]) { $1 })
    }
    /// Whether it shows when the launcher is set like this.
    fileprivate func shows(_ value: ([String]) -> Any?) -> Bool {
        let hidden = (value(Launcher.hidden) as? [Any] ?? []).compactMap { $0 as? String }
        return on.allSatisfy { value($0) as? Bool == true } && !hidden.contains { $0 == hides }
    }
}
/// What to type in the launcher to see rows of one kind.
struct LauncherPrefix: Equatable {
    var text = ""
    /// The one that counts while `text` is empty: a group of commands follows the kind of command it is.
    var otherwise = ""
    /// Other rows behind the same one, by their names.
    var shares: [String] = []
}
extension SettingsList {
    static let launcherRows = (launcherTable["row"] as? [Table] ?? []).map(LauncherRow.init)
}

extension Launcher {
    /// One place in the launcher's file, and what comes there. nil takes it out.
    struct Change { let path: [String], value: Any? }

    fileprivate static let hidden = ["show", "hide"]
    private func value(_ path: [String]) -> Any? { table.get(path) ?? start.get(path) }

    /// Those that this launcher has, each with what it is from the start.
    var rows: [LauncherRow] {
        SettingsList.launcherRows.filter { row in row.on.allSatisfy { value($0) is Bool } }.map { row in
            var row = row
            row.setting.fallback = row.shows { start.get($0) ?? value($0) }
            return row
        }
    }
    /// nil for what can't have one, also because the launcher is older than prefixes.
    func prefix(_ row: LauncherRow) -> LauncherPrefix? {
        guard let path = row.prefix, knows(Array(path.prefix(path.count == 2 ? 2 : 1))) else { return nil }
        func text(_ path: [String]) -> String { value(path) as? String ?? "" }
        let own = text(path)
        let kind = path.count == 2 ? nil : path[2].hasPrefix("script:") ? "own_commands" : "mac_commands"
        let same = own.isEmpty ? [] : rows.filter { other in other.prefix.map { $0 != path && text($0).lowercased() == own.lowercased() } ?? false }
        return LauncherPrefix(text: own, otherwise: own.isEmpty ? kind.map { text(["prefix", $0]) } ?? "" : "", shares: same.map(\.setting.name))
    }
    func shows(_ row: LauncherRow) -> Bool { row.shows(value) }
    /// What has to change for a row to show, or to be gone. Other names that are left out stay so.
    func changes(_ row: LauncherRow, show: Bool) -> [Change] {
        var all = show ? row.on.filter { value($0) as? Bool != true }.map { Change(path: $0, value: true) } : []
        if let ids = row.hides {
            if has(ids, in: Self.hidden) == show { all.append(Change(path: Self.hidden, value: list(Self.hidden).filter { $0 != ids } + (show ? [] : [ids]))) }
        } else if !show {
            all.append(Change(path: row.on.last!, value: false))
        }
        return all
    }
}
