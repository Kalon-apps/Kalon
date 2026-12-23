import AppKit

/// What is behind the small pictures: the person's screen blurred, one plain colour, or the screen as it is.
struct Backdrop: Equatable {
    enum Kind: String, CaseIterable { case blur, colour, nothing }
    var kind = Kind.blur
    /// How far the blur reaches, in points, and how much of the theme's colour lies over it.
    var blur = 12, tint: CGFloat = 0.25
    /// Without it, a plain colour does: small pictures need something calm behind them.
    var canBlur = Self.call != nil

    /// How much of the colour there is. Never none at all: macOS blurs only behind some colour, and a click on nothing goes to the window below.
    var strength: CGFloat {
        switch kind {
        case .blur where canBlur: max(0.03, tint * 0.93)
        case .nothing: 0.03
        default: 0.93
        }
    }
    var radius: Int { kind == .blur && canBlur ? blur : 0 }

    func use(on window: NSWindow) { if radius > 0 { _ = Self.call?(Self.me, window.windowNumber, Int32(radius)) } }
    private static let library = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
    private static let me = PrivateCall.function(library, "CGSMainConnectionID", as: (@convention(c) () -> Int32).self)?() ?? 0
    private static let call = PrivateCall.function(
        library, "CGSSetWindowBackgroundBlurRadius", as: (@convention(c) (Int32, Int, Int32) -> Int32).self)
}
extension Backdrop {
    init(_ config: Config) {
        self.init(
            kind: Kind(rawValue: config.str("wallpaper", "background")) ?? .blur, blur: Int(config.num("wallpaper", "blur")),
            tint: config.num("wallpaper", "tint"))
    }
}
