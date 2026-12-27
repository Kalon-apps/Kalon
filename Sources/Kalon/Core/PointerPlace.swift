import AppKit

extension NSRect {
    /// Whether the pointer is in it, for a box on the screen. At the very top of the screen macOS puts the pointer on the upper edge of
    /// the box, which `contains` counts as outside.
    func holds(pointer: NSPoint) -> Bool { NSMouseInRect(pointer, self, false) }
}
