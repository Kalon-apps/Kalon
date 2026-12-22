import AppKit

/// The menu behind a right click on an empty part of the bar.
enum BarMenu {
    static func make() -> NSMenu {
        let menu = NSMenu()
        let config = BarApp.shared.config
        let looks = ((try? FileManager.default.contentsOfDirectory(atPath: config.dir.appendingPathComponent("looks").path)) ?? []).filter {
            $0.hasSuffix(".toml")
        }.map { String($0.dropLast(5)) }.sorted()
        menu.addItem(choices("Position", "position", ["top", "bottom", "left", "right"], config.str("bar", "position")))
        menu.addItem(choices("Look", "look", looks, config.str("bar", "look")))
        menu.addItem(.separator())
        for (title, action) in [("Settings…", "settings.open"), ("Edit the settings file", "bar.config"), ("Reload", "bar.reload"), ("Quit dbar", "bar.quit")] {
            menu.addItem(Item(title, action))
        }
        return menu
    }
    private static func choices(_ title: String, _ key: String, _ values: [String], _ current: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let list = NSMenu()
        for value in values {
            let choice = Item(value.capitalized, "bar.\(key).\(value)")
            choice.state = value == current ? .on : .off
            list.addItem(choice)
        }
        item.submenu = list
        return item
    }
    private final class Item: NSMenuItem {
        private let name: String
        init(_ title: String, _ action: String) {
            name = action
            super.init(title: title, action: #selector(choose), keyEquivalent: "")
            target = self
        }
        required init(coder: NSCoder) { fatalError("made in code only") }
        @objc private func choose() { Actions.perform(name) }
    }
}
