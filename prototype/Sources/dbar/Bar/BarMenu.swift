import AppKit

/// The menu behind a right click on an empty part of the bar.
enum BarMenu {
    static func make() -> NSMenu {
        let menu = NSMenu()
        let config = BarApp.shared.config
        menu.addItem(Item("About This Mac", "mac.about"))
        menu.addItem(Item("System Settings…", "mac.settings"))
        menu.addItem(.separator())
        let looks = Shelf.names("looks", "toml", in: [config.dir, Shelf.folder])
        menu.addItem(choices("Position", "position", ["top", "bottom", "left", "right"], config.str("bar", "position")))
        menu.addItem(choices("Look", "look", looks, config.str("bar", "look")))
        if let icons { menu.addItem(icons) }
        if AppleMenuBar.canFade { menu.addItem(toggle("Keep Apple’s menu bar away", "hide_apple_menu")) }
        if OmniWMRoom.possible { menu.addItem(toggle("Keep OmniWM’s windows clear of the bar", "omniwm_room")) }
        menu.addItem(.separator())
        for (title, action) in [("Settings…", "settings.open"), ("Edit the settings file", "bar.config"), ("Reload", "bar.reload"), ("Quit dbar", "bar.quit")] {
            menu.addItem(Item(title, action))
        }
        return menu
    }
    /// Each of the other apps' icons, to show or hide.
    private static var icons: NSMenuItem? {
        let hidden = (BarApp.shared.config.root.get(["widget", "tray", "hide"]) as? [Any] ?? []).compactMap { $0 as? String }
        let all = SeenIcon.list(MenuBarIconsSource.shared.icons)
        guard !all.isEmpty else { return nil }
        let item = NSMenuItem(title: "Menu bar icons", action: nil, keyEquivalent: "")
        item.submenu = NSMenu()
        for icon in all {
            let off = icon.isHidden(by: hidden)
            let choice = Item(icon.hint.isEmpty ? icon.name : icon.hint) {
                BarApp.shared.icon(off ? hidden.first { [icon.id, icon.name, icon.bundle].contains($0) } ?? icon.id : icon.id, shown: off)
            }
            choice.state = off ? .off : .on
            item.submenu?.addItem(choice)
        }
        return item
    }
    private static func toggle(_ title: String, _ key: String) -> NSMenuItem {
        let item = Item(title) { BarApp.shared.flip(key) }
        item.state = BarApp.shared.config.flag("bar", key) ? .on : .off
        return item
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
        private let act: () -> Void
        convenience init(_ title: String, _ action: String) { self.init(title) { Actions.perform(action) } }
        init(_ title: String, _ act: @escaping () -> Void) {
            self.act = act
            super.init(title: title, action: #selector(choose), keyEquivalent: "")
            target = self
        }
        required init(coder: NSCoder) { fatalError("made in code only") }
        @objc private func choose() { act() }
    }
}
