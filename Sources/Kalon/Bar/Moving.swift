import AppKit

/// Text that is too long for its place. It waits a moment, glides to its end and stays there.
/// macOS moves it by itself, so the bar has nothing to do meanwhile.
final class GlideLayer: CALayer {
    let text: NSAttributedString, room: CGFloat, seconds: Double
    /// The edges fade over this many points, outside of `room`. Beside a picture there may be less space for that.
    static let soft: CGFloat = 5

    init(_ text: NSAttributedString, size: NSSize, room: CGFloat, fade: (left: CGFloat, right: CGFloat), seconds: Double, scale: CGFloat) {
        self.text = text
        self.room = room
        self.seconds = seconds
        super.init()
        let picture = NSImage(size: size, flipped: true) { box in
            text.draw(with: box, options: .usesLineFragmentOrigin)
            return true
        }
        let line = CALayer()
        line.contentsScale = scale
        line.contents = picture.layerContents(forContentsScale: scale)
        line.anchorPoint = .zero
        line.bounds.size = size
        let far = fade.left - (size.width - room)
        line.position = CGPoint(x: far, y: 0)
        bounds.size = NSSize(width: fade.left + room + fade.right, height: size.height)
        let edges = CAGradientLayer()
        edges.frame = bounds
        edges.startPoint = CGPoint(x: 0, y: 0.5)
        edges.endPoint = CGPoint(x: 1, y: 0.5)
        edges.colors = [NSColor.clear, .black, .black, .clear].map(\.cgColor)
        edges.locations = [0, fade.left / bounds.width, 1 - fade.right / bounds.width, 1].map { NSNumber(value: $0) }
        mask = edges
        addSublayer(line)

        let times = Self.times(distance: size.width - room, seconds: seconds)
        let glide = CAKeyframeAnimation(keyPath: "position.x")
        glide.values = [fade.left, fade.left, far]
        glide.keyTimes = [0, NSNumber(value: times.wait / (times.wait + times.move)), 1]
        glide.timingFunctions = [CAMediaTimingFunction(name: .linear), CAMediaTimingFunction(name: .easeInEaseOut)]
        glide.duration = times.wait + times.move
        glide.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        line.add(glide, forKey: "glide")
    }
    override init(layer: Any) {
        text = (layer as? GlideLayer)?.text ?? NSAttributedString()
        room = (layer as? GlideLayer)?.room ?? 0
        seconds = (layer as? GlideLayer)?.seconds ?? 0
        super.init(layer: layer)
    }
    required init?(coder: NSCoder) { nil }

    /// Slow enough to read, and at its end a little before the text goes.
    static func times(distance: Double, seconds: Double) -> (wait: Double, move: Double) {
        let wait = min(1, seconds * 0.2)
        return (wait, max(0.1, min(seconds * 0.65, max(1, distance / 35))))
    }
}

/// Bars that dance while something plays. They do not listen to the sound: that would need a recording, and work all the time.
final class WaveLayer: CALayer {
    /// Large stands for the text on a bar at the side. Small is an icon beside the text.
    enum Shape {
        case large, small
        var count: Int { self == .large ? 6 : 4 }
        var width: CGFloat { self == .large ? 3 : 2.5 }
        var space: CGFloat { self == .large ? 2.5 : 2 }
        var size: NSSize { NSSize(width: CGFloat(count) * width + CGFloat(count - 1) * space, height: self == .large ? 22 : 14) }
    }
    let dances: Bool, color: NSColor

    init(_ color: NSColor, dances: Bool, shape: Shape = .large) {
        self.dances = dances
        self.color = color
        super.init()
        let size = shape.size
        bounds.size = size
        for index in 0..<shape.count {
            let bar = CALayer()
            bar.backgroundColor = color.cgColor
            bar.cornerRadius = shape.width / 2
            bar.frame = NSRect(x: CGFloat(index) * (shape.width + shape.space), y: 0, width: shape.width, height: size.height)
            let rest = [0.35, 0.6, 0.9, 0.7, 0.5, 0.3][index]
            bar.bounds.size.height = max(shape.width, size.height * (dances ? rest : 0.2))
            addSublayer(bar)
            guard dances, !Motion.still else { continue }
            let dance = CAKeyframeAnimation(keyPath: "bounds.size.height")
            dance.values = Self.steps(index).map { $0 * size.height }
            dance.calculationMode = .cubic
            dance.duration = 2.2 + Double(index) * 0.37  // never in step with each other
            dance.repeatCount = .infinity
            dance.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
            bar.add(dance, forKey: "dance")
        }
    }
    override init(layer: Any) {
        dances = (layer as? WaveLayer)?.dances ?? false
        color = (layer as? WaveLayer)?.color ?? .clear
        super.init(layer: layer)
    }
    required init?(coder: NSCoder) { nil }

    /// Heights from 0 to 1 that end where they began.
    private static func steps(_ index: Int) -> [CGFloat] {
        let heights: [CGFloat] = [0.3, 0.75, 0.45, 1, 0.55, 0.85, 0.25, 0.65]
        let turned = Array(heights[index...] + heights[..<index])
        return turned + [turned[0]]
    }
}
