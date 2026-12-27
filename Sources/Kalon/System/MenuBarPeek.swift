import AppKit

/// Looks at the menu bar of macOS while it is hidden, without anyone seeing it.
///
/// macOS only draws the icons while its menu bar is on screen. So it is asked to show the bar, but fully transparent.
/// For the few milliseconds of copying the bar is faintly there, a tenth of its strength, and the pictures get
/// their full strength back afterwards. If Kalon ended halfway, macOS would undo all of it by itself.
enum MenuBarPeek {
    private typealias Show = @convention(c) (Int32, CGDirectDisplayID, Bool) -> Int32
    private static let me = AppleMenuBar.me
    private static let show = PrivateCall.function(AppleMenuBar.library, "SLSSetMenuBarVisibilityOverrideOnDisplay", as: Show.self)
    static let faint: Float = 0.1

    /// Not in a rehearsal, not over a full screen app, not while the bar is on show anyway, and not when the pointer is
    /// so close that somebody might click there.
    static var allowed: Bool {
        guard !Rehearsal.quiet, show != nil, AppleMenuBar.canFade, CGPreflightScreenCaptureAccess(), let screen = NSScreen.screens.first else { return false }
        let pointer = NSEvent.mouseLocation
        let near = screen.frame.holds(pointer: pointer) && pointer.y > screen.frame.maxY - 70
        let covered = Spaces.fullScreen || WorkspaceSource.shared.covered.contains(CGMainDisplayID())
        return !near && NSEvent.pressedMouseButtons == 0 && !covered && MenuBarArt.windows().isEmpty
    }

    /// Pictures of all icons that are there. Takes about half a second, so never on the main queue.
    static func look() -> [(window: MenuBarArt.Window, picture: CGImage)] {
        guard let show else { return [] }
        let display = CGMainDisplayID()
        var found: [(MenuBarArt.Window, CGImage)] = []
        AppleMenuBar.set(0)
        _ = show(me, display, true)
        if wait(0.6, until: { !MenuBarArt.windows().isEmpty }) {
            usleep(60_000)  // the last ones arrive a moment later
            let windows = MenuBarArt.windows()
            AppleMenuBar.set(faint)
            found = MenuBarArt.capture(windows)
            AppleMenuBar.set(0)
        }
        _ = show(me, display, false)
        _ = wait(0.8) { !MenuBarArt.barIsOnScreen }
        AppleMenuBar.settle()
        return found
    }
    private static func wait(_ seconds: Double, until ready: () -> Bool) -> Bool {
        for _ in 0..<Int(seconds / 0.03) {
            if ready() { return true }
            usleep(30_000)
        }
        return ready()
    }
}
