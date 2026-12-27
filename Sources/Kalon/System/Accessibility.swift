import ApplicationServices
import Foundation

/// Reading other apps' windows and menus the way a screen reader does.
extension AXUIElement {
    private func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }
    /// Tells "it has none" (success with nothing) from "it did not answer".
    func ask(_ name: String) -> Result<AXUIElement?, NoAnswer> {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(self, name as CFString, &value) {
        case .success: return .success(value.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil })
        case .cannotComplete: return .failure(NoAnswer())
        default: return .success(nil)
        }
    }
    struct NoAnswer: Error {}

    func text(_ name: String) -> String? { value(name) as? String }
    func flag(_ name: String) -> Bool { value(name) as? Bool ?? false }
    func number(_ name: String) -> Int? { value(name) as? Int }
    func list(_ name: String) -> [AXUIElement] { value(name) as? [AXUIElement] ?? [] }
    func child(_ name: String) -> AXUIElement? { value(name).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil } }
    var children: [AXUIElement] { list("AXChildren") }

    var position: CGPoint {
        var at = CGPoint.zero
        if let v = value("AXPosition"), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgPoint, &at) }
        return at
    }
    var size: CGSize {
        var size = CGSize.zero
        if let v = value("AXSize"), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgSize, &size) }
        return size
    }
    /// The middle, measured from the left of the screen.
    var middle: CGFloat { position.x + size.width / 2 }
    func move(to spot: CGPoint) {
        var spot = spot
        if let v = AXValueCreate(.cgPoint, &spot) { AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, v) }
    }
    /// Waits for the other app, so never on the main queue.
    func press() {
        if Rehearsal.quiet { return }
        DispatchQueue.global(qos: .userInitiated).async { AXUIElementPerformAction(self, kAXPressAction as CFString) }
    }

    /// The icons in the part of the menu bar on the right. A bubble that an icon opened hangs there as well, and is no icon.
    var icons: [AXUIElement] { children.filter { $0.text("AXRole") == "AXMenuBarItem" } }

    /// Several answers at the price of one. `nil` when the app did not answer.
    func answers(_ names: [String]) -> Answers? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(self, names as CFArray, [], &values) == .success, let values = values as? [AnyObject] else { return nil }
        return Answers(all: Dictionary(uniqueKeysWithValues: zip(names, values)))
    }
    struct Answers {
        /// Something in place of a missing answer is of a type nobody asks for.
        let all: [String: AnyObject]
        func text(_ name: String) -> String? { all[name] as? String }
        private func value<T>(_ name: String, _ type: AXValueType, _ start: T) -> T? {
            var out = start
            guard let v = all[name], CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, type, &out) else { return nil }
            return out
        }
        var size: CGSize? { value("AXSize", .cgSize, CGSize.zero) }
        /// Nothing in the menu bar has its middle at the very corner: that is what a busy app says.
        var middle: CGFloat? {
            guard let at = value("AXPosition", .cgPoint, CGPoint.zero), at != .zero else { return nil }
            return at.x + (size?.width ?? 0) / 2
        }
        /// What an app says about its icon, if anything.
        var about: String? { [text("AXHelp"), text("AXDescription")].compactMap { $0 }.first { !$0.isEmpty } }
        /// The same with its title, to tell the icons of one app apart.
        var said: String { [text("AXTitle"), about].compactMap { $0 }.joined(separator: "\n") }
    }

    /// The first row of an icon's menu, read without opening it. A long one is no status but a message.
    /// The app gets its menu ready as if it opened, although nothing shows, so this is not for asking all the time.
    var firstRow: String? {
        AXUIElementSetMessagingTimeout(self, 0.25)
        guard let row = first?.first?.text("AXTitle")?.trimmingCharacters(in: .whitespacesAndNewlines), !row.isEmpty, row.count <= 60 else { return nil }
        return row
    }
    private var first: AXUIElement? {
        var found: CFArray?
        guard AXUIElementCopyAttributeValues(self, "AXChildren" as CFString, 0, 1, &found) == .success else { return nil }
        let child = (found as? [AXUIElement])?.first
        child.map { _ = AXUIElementSetMessagingTimeout($0, 0.25) }
        return child
    }

    /// The entries of a menu bar item or a submenu, read without opening it.
    var menu: [MenuEntry] {
        children.flatMap(\.children).map { item in
            let title = (item.text("AXTitle") ?? item.text("AXDescription") ?? "").split(separator: "\n").first.map(String.init) ?? ""
            return MenuEntry(
                title: title, enabled: item.flag("AXEnabled"), checked: item.text("AXMenuItemMarkChar")?.isEmpty == false, opens: !item.children.isEmpty,
                element: item)
        }
    }
}

struct MenuEntry: Identifiable {
    let id = UUID()
    let title: String, enabled: Bool, checked: Bool, opens: Bool, element: AXUIElement
    var separator: Bool { title.isEmpty }
}
