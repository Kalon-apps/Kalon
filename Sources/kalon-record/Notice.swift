import AppKit

/// A few words at the top of every screen, for a recording that would otherwise start unnoticed. It is this program's own
/// window, so it is left out of the film, and it needs no bar.
final class Notice {
    /// The whole of it is one button, and it takes the first click: another program is in front.
    private final class Pill: NSView {
        var clicked: () -> Void = {}
        override func hitTest(_ spot: NSPoint) -> NSView? { frame.contains(spot) ? self : nil }
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        override func mouseDown(with _: NSEvent) { clicked() }
    }
    private var panels: [NSPanel] = []

    static func pill(_ words: String, clicked: (() -> Void)?) -> NSView {
        let label = NSTextField(labelWithString: words)
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = .white
        label.sizeToFit()
        let box = NSRect(x: 0, y: 0, width: label.frame.width + 36, height: 38)
        let back = Pill(frame: box)
        back.clicked = clicked ?? {}
        back.wantsLayer = true
        back.layer?.backgroundColor = NSColor(red: 0.72, green: 0.11, blue: 0.1, alpha: 0.96).cgColor
        back.layer?.cornerRadius = 19
        label.setFrameOrigin(NSPoint(x: 18, y: (38 - label.frame.height) / 2))
        back.addSubview(label)
        return back
    }

    func say(_ words: String, clicked: (() -> Void)? = nil) {
        hide()
        for screen in NSScreen.screens {
            let back = Self.pill(words, clicked: clicked)
            let box = back.frame
            let panel = NSPanel(contentRect: box, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.ignoresMouseEvents = clicked == nil
            panel.contentView = back
            // Below the menu bar and the notch.
            let top = screen.frame.maxY - max(screen.safeAreaInsets.top, 24) - 16
            panel.setFrameOrigin(NSPoint(x: screen.frame.midX - box.width / 2, y: top - box.height))
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }
    func hide() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}
