import AppKit

/// A panel's shape on its way to another one: a spring for each of the four numbers that change.
struct PanelFlight {
    /// How fast the two ends along the bar, the reach and the distance from the bar change, in points a second.
    struct Speed: Equatable { var start = 0.0, end = 0.0, depth = 0.0, lift = 0.0 }
    let goal: PanelShape, seconds: Double
    private let springs: [Spring]

    /// Keyframes in a second. The screen draws what is between them by itself.
    static let rate = 120.0

    /// `pace` is the person's own speed, as in Motion. `near` is how close to the goal counts as there, in points.
    init(from: PanelShape, _ speed: Speed = .init(), to goal: PanelShape, _ style: PanelStyle, leaving: Bool = false, pace: Double = Motion.pace) {
        self.goal = goal
        func spring(_ a: CGFloat, _ speed: Double, _ b: CGFloat, _ response: Double) -> Spring {
            Spring(from: a, speed: speed, to: b, response: (leaving ? style.leaving : response) * pace, damping: leaving ? 1 : style.damping)
        }
        let springs = [
            spring(from.start, speed.start, goal.start, style.across), spring(from.end, speed.end, goal.end, style.across),
            spring(from.depth, speed.depth, goal.depth, style.away), spring(from.lift, speed.lift, goal.lift, style.away),
        ]
        self.springs = springs
        // What leaves fades away meanwhile, so its last points are not waited for.
        let near = leaving ? 3.0 : 0.5
        var frames = 1
        while frames < Int(2.5 * Self.rate), !springs.allSatisfy({ $0.rests(Double(frames) / Self.rate, within: near) }) { frames += 1 }
        seconds = Double(frames) / Self.rate
    }
    func at(_ time: Double) -> (shape: PanelShape, speed: Speed) {
        let now = springs.map { $0.at(time) }
        var shape = goal
        (shape.start, shape.end, shape.depth, shape.lift) = (now[0].value, max(now[0].value, now[1].value), max(0, now[2].value), now[3].value)
        return (shape, Speed(start: now[0].speed, end: now[1].speed, depth: now[2].speed, lift: now[3].speed))
    }
    /// The shape at every keyframe. The last one is exactly the goal.
    var shapes: [PanelShape] {
        let frames = Int((seconds * Self.rate).rounded())
        return (0..<frames).map { at(Double($0) / Self.rate).shape } + [goal]
    }
}
