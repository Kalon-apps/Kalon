import AppKit

/// An icon that is or was in the menu bar, for choosing which to show. The bar writes the list, because only it may read the menu bar.
struct SeenIcon: Codable, Identifiable, Equatable {
    /// What to put in the list of hidden ones: the app's name, or this one icon where an app has several.
    let id: String
    let name: String, hint: String, icon: String, bundle: String
    private static var last: [SeenIcon] = []

    static func list(_ icons: [MenuBarIcon]) -> [SeenIcon] {
        icons.map {
            SeenIcon(id: $0.isAlone ? $0.name : $0.id, name: $0.name, hint: $0.isAlone || $0.hint == $0.name ? "" : $0.hint, icon: $0.id, bundle: $0.bundle)
        }
    }
    static func remember(_ icons: [MenuBarIcon]) {
        let now = list(icons)
        guard now.map(\.id) != last.map(\.id), !now.isEmpty, !Rehearsal.unseen else { return }
        last = now
        try? JSONEncoder().encode(now).write(to: MenuBarArt.names, options: .atomic)
    }
    /// Those in the menu bar now, and after them hidden ones whose app is not running.
    static func all(hidden: [String]) -> [SeenIcon] {
        let seen = (try? JSONDecoder().decode([SeenIcon].self, from: Data(contentsOf: MenuBarArt.names))) ?? []
        return seen
            + hidden.filter { name in !seen.contains { [$0.id, $0.name, $0.bundle].contains(name) } }.map {
                SeenIcon(id: $0, name: $0, hint: "Not running", icon: "", bundle: $0)
            }
    }
    var picture: NSImage? { MenuBarArt.picture(id: icon, bundle: bundle) }
    func isHidden(by list: [String]) -> Bool { [id, name, bundle].contains { list.contains($0) } }
}
