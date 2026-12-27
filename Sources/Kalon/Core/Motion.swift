import AppKit

/// How things move. Things that change place or size arrive with a little too much energy and settle; colours and opacity never do.
/// The numbers are the published ones of Material 3's expressive motion.
struct Motion {
    let x1: Double, y1: Double, x2: Double, y2: Double, time: Double
    static let place = Motion(x1: 0.38, y1: 1.21, x2: 0.22, y2: 1, time: 0.5)
    static let quickPlace = Motion(x1: 0.42, y1: 1.67, x2: 0.21, y2: 0.9, time: 0.35)
    static let fade = Motion(x1: 0.34, y1: 0.8, x2: 0.34, y2: 1, time: 0.2)
    static let leave = Motion(x1: 0.3, y1: 0, x2: 0.2, y2: 1, time: 0.3)
    /// Something that grows over the whole screen.
    static let spread = Motion(x1: 0.4, y1: 0, x2: 0.3, y2: 1, time: 0.7)

    /// The person's own speed, where 1 is the normal one and 0 is no movement at all.
    static var pace = 1.0
    /// How panels move, one of PanelStyle's names, and how much the person's own style swings.
    static var style = PanelStyle.usual, damping = 1.0
    static func use(_ config: Config) {
        pace = config.num("panel", "animation") / 0.5 * (Double(ProcessInfo.processInfo.environment["KALON_SLOW"] ?? "") ?? 1)
        style = config.str("panel", "style")
        damping = min(1, max(0.4, config.num("panel", "damping")))
    }
    /// Someone who gets sick from movement still sees things fade.
    static var still: Bool { pace == 0 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var seconds: Double { time * Self.pace }
    var timing: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2)) }
}

extension CALayer {
    /// Changes one thing about this layer, from where it can be seen to be now, also in the middle of a movement. Without a motion it is there at once.
    func glide(_ key: String, to value: Any?, _ motion: Motion?) {
        let now = animation(forKey: key) == nil ? self.value(forKey: key) : presentation()?.value(forKey: key) ?? self.value(forKey: key)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setValue(value, forKey: key)
        CATransaction.commit()
        removeAnimation(forKey: key)
        guard let motion, let now else { return }
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = now
        move.toValue = value
        move.duration = motion.seconds
        move.timingFunction = motion.timing
        add(move, forKey: key)
    }
}
