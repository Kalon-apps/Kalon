import AppKit

/// What makes the screen larger. The tests have one that only pretends.
protocol ZoomEngine: AnyObject {
    /// How large the screen is shown right now, whoever made it so. nil when there is no answer.
    var factor: CGFloat? { get }
    /// `false` when it was refused.
    func show(_ view: ZoomView, sharp: Bool) -> Bool
}

/// The zoom of macOS itself, which its own Accessibility settings use too. The graphics chip draws the screen larger as it is, so there is
/// no picture of the screen in memory, no window and no permission. It belongs to macOS and not to this program: if Kalon ends without
/// taking it back, the screen may stay as it is.
final class SkyLightZoom: ZoomEngine {
    private typealias Me = @convention(c) () -> Int32
    private typealias Read = @convention(c) (Int32, UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<CGFloat>, UnsafeMutablePointer<Bool>) -> Int32
    /// The middle of the view, how large, whether pixels are soft, whether to move the pointer, and how fast to get there, where 0 is at once.
    /// Without the last two macOS takes whatever happens to be in their place, and zooms slowly, late or not at all.
    private typealias Write = @convention(c) (Int32, UnsafeMutablePointer<CGPoint>, CGFloat, Bool, Int32, CGFloat) -> Int32
    private static let library = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    private let me: Int32, read: Read, write: Write

    /// Only for Kalon itself: a test or a hidden copy must never change what somebody sees.
    static func ifAllowed() -> SkyLightZoom? { Events.mayUseTheMac(bundle: Bundle.main.bundleIdentifier, rehearsal: Rehearsal.quiet) ? SkyLightZoom() : nil }
    private init?() {
        guard let me = PrivateCall.function(Self.library, "SLSMainConnectionID", as: Me.self),
            let read = PrivateCall.function(Self.library, "SLSGetZoomParameters", as: Read.self),
            let write = PrivateCall.function(Self.library, "SLSSetZoomParameters", as: Write.self)
        else { return nil }
        (self.me, self.read, self.write) = (me(), read, write)
    }

    var factor: CGFloat? {
        var middle = CGPoint.zero, factor: CGFloat = 0, soft = false
        return read(me, &middle, &factor, &soft) == 0 && factor >= 1 ? factor : nil
    }
    func show(_ view: ZoomView, sharp: Bool) -> Bool {
        var middle = view.request
        return write(me, &middle, view.factor, !sharp, 0, 0) == 0
    }
}
