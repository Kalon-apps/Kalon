import AppKit

/// Keeps the menu bar of macOS from coming down when the pointer reaches the top of the screen.
///
/// macOS is told once to draw it fully transparent, and a transparent menu bar does not take clicks either. Nothing has to watch
/// the pointer. When Kalon ends, macOS shows it again by itself.
enum AppleMenuBar {
    private typealias Fade = @convention(c) (Int32, Double, Double, Float) -> Int32
    static let library = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    static let me = PrivateCall.function(library, "SLSMainConnectionID", as: (@convention(c) () -> Int32).self)?() ?? 0
    private static let fade = PrivateCall.function(library, "SLSSetMenuBarInsetAndAlpha", as: Fade.self)
    static var canFade: Bool { fade != nil }

    private(set) static var away = false
    private static var watches: [NSObjectProtocol] = []

    static func use(_ on: Bool) {
        guard !Rehearsal.quiet, on != away else { return }
        away = on
        settle()
        let center = NSWorkspace.shared.notificationCenter
        watches.forEach(center.removeObserver)
        // macOS forgets it at times, such as after Mission Control or sleep.
        let moments = [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification]
        watches = on ? moments.map { center.addObserver(forName: $0, object: nil, queue: .main) { _ in settle() } } : []
    }
    /// The way it should be while nobody looks at the icons in it.
    static func settle() { set(away ? 0 : 1) }
    /// Costs a few millionths of a second, so the bar also says it again whenever the pointer arrives.
    static func remind() { if away { settle() } }
    static func set(_ strength: Float) { _ = fade?(me, 0, 1, strength) }
}
