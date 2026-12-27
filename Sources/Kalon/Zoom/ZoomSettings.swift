import CoreGraphics

/// What the person chose for zooming.
struct ZoomSettings: Equatable {
    /// Each larger than the one before.
    let steps: [CGFloat]
    /// How long a step takes. 0 is at once.
    let seconds: Double
    let follow: ZoomFollow
    /// Pixels as squares, instead of soft ones.
    let sharp: Bool

    init(_ config: Config) {
        steps = Set((config.root.get(["zoom", "steps"]) as? [Any] ?? []).compactMap { $0 as? Double }).sorted().map { CGFloat($0) }
        seconds = Double(config.num("zoom", "animation"))
        follow = ZoomFollow(rawValue: config.str("zoom", "follow")) ?? .pointer
        sharp = config.str("zoom", "pixels") == "sharp"
    }
}
extension Zoom {
    /// The keys for each action, as they stand in the settings. Empty is none.
    static func shortcuts(_ config: Config) -> [(keys: String, action: String)] {
        [("zoom_in", "zoom.in"), ("zoom_out", "zoom.out"), ("reset", "zoom.reset"), ("toggle", "zoom.toggle")].map { (config.str("zoom", $0.0), $0.1) }
    }
}
