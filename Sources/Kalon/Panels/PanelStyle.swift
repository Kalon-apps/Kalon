import AppKit

/// The styles of movement besides the usual one, "lively", each a line of numbers. A new one is a new line here and its name in settings.toml.
struct PanelStyle {
    /// The spring along the bar and the one away from it: the seconds of one swing. Then the same for leaving.
    var across = 0.36, away = 0.36, leaving = 0.24
    /// 1 never passes its goal.
    var damping = 1.0
    /// How much of its width it has when it comes out of the bar.
    var narrow: CGFloat = 1
    /// The content starts this far behind the shape and this much smaller, this many seconds later, on a spring of its own.
    var behind: CGFloat = 0, small: CGFloat = 1, lag = 0.0, follow = 0.0
    /// It only fades in and out where it belongs.
    var fades = false

    static let usual = "lively"
    static let all: [String: PanelStyle] = [
        "smooth": .init(),
        "flow": .init(across: 0.52, away: 0.32, narrow: 0.4),
        "depth": .init(across: 0.32, away: 0.32, behind: 22, small: 0.95, lag: 0.05, follow: 0.42),
        "fade": .init(across: 0.26, away: 0.26, fades: true),
        "custom": .init(),  // with the damping of the person's own
    ]
    /// The one in use. nil is the usual one, and also what stands still.
    static var current: PanelStyle? {
        guard !Motion.still, var style = all[Motion.style] else { return nil }
        if Motion.style == "custom" { style.damping = Motion.damping }
        return style
    }
}
