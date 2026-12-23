import AppKit
import IOSurface

/// The new wallpaper once more, just above the desktop and below everything else. macOS takes a moment to read the real one, and until then
/// the old one would be back for an instant when the picker is gone.
enum DesktopCover {
    private static var window: NSWindow?
    /// How long macOS gets.
    private static let patience = 3.0

    static func show(_ image: IOSurface, on frame: CGRect) {
        window?.close()
        let new = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        new.isReleasedWhenClosed = false
        new.title = "Kalon new wallpaper"
        new.hasShadow = false
        new.ignoresMouseEvents = true
        new.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        new.collectionBehavior = [.stationary, .ignoresCycle]  // the other desktops keep their own
        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer!.contents = image
        new.contentView = view
        Rehearsal.hide(new)
        new.orderFrontRegardless()
        window = new
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak new] in
            guard let new else { return }
            new.close()
            new.contentView = nil
            if window === new { window = nil }
        }
    }
}
