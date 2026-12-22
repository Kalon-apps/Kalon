import AppKit
import ApplicationServices

struct MenuEntry: Identifiable {
    let id = UUID(), title: String, enabled: Bool, checked: Bool, separator: Bool, hasChildren: Bool, element: AXUIElement
}

enum AX {
    static func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
    static func children(_ e: AXUIElement) -> [AXUIElement] { attr(e, "AXChildren") as? [AXUIElement] ?? [] }
    static func x(_ e: AXUIElement) -> CGFloat {
        var p = CGPoint.zero, s = CGSize.zero
        if let v = attr(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
        if let v = attr(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
        return p.x + s.width / 2
    }
    /// The entries of a tray item or of a submenu, read without opening it.
    static func menu(_ e: AXUIElement) -> [MenuEntry] {
        children(e).flatMap(children).map { i in
            let raw = attr(i, "AXTitle") as? String ?? attr(i, "AXDescription") as? String ?? ""
            let title = raw.split(separator: "\n").first.map(String.init) ?? ""
            return MenuEntry(title: title, enabled: attr(i, "AXEnabled") as? Bool ?? false, checked: !(attr(i, "AXMenuItemMarkChar") as? String ?? "").isEmpty,
                             separator: title.isEmpty, hasChildren: !children(i).isEmpty, element: i)
        }
    }
    static func press(_ e: AXUIElement) { DispatchQueue.global(qos: .userInitiated).async { AXUIElementPerformAction(e, "AXPress" as CFString) } }
}
