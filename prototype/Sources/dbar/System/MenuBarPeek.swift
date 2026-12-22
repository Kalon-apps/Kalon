import AppKit

/// Looks at the menu bar of macOS while it is hidden, without anyone seeing it.
///
/// macOS only draws the icons while its menu bar is on screen. So it is asked to show the bar, but fully transparent.
/// For the few milliseconds of copying the bar is faintly there, a tenth of its strength, and the pictures get
/// their full strength back afterwards. If dbar ended halfway, macOS would undo all of it by itself.
enum MenuBarPeek {
    private typealias Show = @convention(c) (Int32, CGDirectDisplayID, Bool) -> Int32
    private typealias Fade = @convention(c) (Int32, Double, Double, Float) -> Int32
    private static let library = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    private static let me = PrivateCall.function(library, "SLSMainConnectionID", as: (@convention(c) () -> Int32).self)?() ?? 0
    private static let show = PrivateCall.function(library, "SLSSetMenuBarVisibilityOverrideOnDisplay", as: Show.self)
    private static let fade = PrivateCall.function(library, "SLSSetMenuBarInsetAndAlpha", as: Fade.self)
    static let faint: Float = 0.1

    /// Not in a rehearsal, not over a full screen app, not while the bar is on show anyway, and not when the pointer is
    /// so close that somebody might click there.
    static var allowed: Bool {
        guard !Rehearsal.quiet, show != nil, fade != nil, CGPreflightScreenCaptureAccess(), let screen = NSScreen.screens.first else { return false }
        let pointer = NSEvent.mouseLocation
        let near = screen.frame.contains(pointer) && pointer.y > screen.frame.maxY - 70
        return !near && NSEvent.pressedMouseButtons == 0 && !Spaces.fullScreen && MenuBarArt.windows().isEmpty
    }

    /// Pictures of all icons that are there. Takes about half a second, so never on the main queue.
    static func look() -> [(window: MenuBarArt.Window, picture: CGImage)] {
        guard let show, let fade else { return [] }
        let display = CGMainDisplayID()
        var found: [(MenuBarArt.Window, CGImage)] = []
        _ = fade(me, 0, 1, 0)
        _ = show(me, display, true)
        if wait(0.6, until: { !MenuBarArt.windows().isEmpty }) {
            usleep(60_000)  // the last ones arrive a moment later
            let windows = MenuBarArt.windows()
            _ = fade(me, 0, 1, faint)
            found = MenuBarArt.capture(windows)
            _ = fade(me, 0, 1, 0)
        }
        _ = show(me, display, false)
        _ = wait(0.8) { !MenuBarArt.barIsOnScreen }
        _ = fade(me, 0, 1, 1)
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
