import AppKit
import IOSurface

/// A wallpaper on the whole screen, as if it were on the desktop already. A new one fades in, or spreads as a growing circle.
final class BigPicture {
    /// Its corners are so round that it is a circle. macOS cuts that much faster than any mask.
    let layer = CALayer()
    private let inside = CALayer(), size: CGSize
    /// What is on show, for as long as it is.
    private(set) var image: IOSurface?

    init(_ size: CGSize) {
        self.size = size
        layer.masksToBounds = true
        layer.addSublayer(inside)
        open()
    }

    /// The last picture stays below until the new one covers it, and then it is gone.
    func show(_ image: IOSurface, _ motion: Motion? = .fade) {
        self.image = image
        let old = inside.sublayers ?? []
        old.dropLast().forEach { $0.removeFromSuperlayer() }  // someone flips fast
        let new = CALayer()
        new.frame = CGRect(origin: .zero, size: size)
        new.contents = image
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak inside, weak new] in
            guard let new, let all = inside?.sublayers, let place = all.firstIndex(of: new) else { return }
            all[..<place].forEach { $0.removeFromSuperlayer() }
        }
        inside.addSublayer(new)
        if motion != nil {
            new.opacity = 0
            new.glide("opacity", to: Float(1), motion)
        }
        CATransaction.commit()
    }
    /// Fades away, back to what is below.
    func clear() {
        image = nil
        let old = inside.sublayers ?? []
        CATransaction.begin()
        CATransaction.setCompletionBlock { old.forEach { $0.removeFromSuperlayer() } }
        old.forEach { $0.glide("opacity", to: Float(0), .fade) }
        CATransaction.commit()
    }

    // MARK: the circle
    /// Begins as nothing at this spot and grows until it covers the screen.
    func spread(from spot: CGPoint, _ done: @escaping () -> Void) {
        cut(0, at: spot, nil)
        let corners = [CGPoint.zero, CGPoint(x: size.width, y: 0), CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: size.height)]
        let far = corners.map { hypot($0.x - spot.x, $0.y - spot.y) }.max() ?? 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            self?.open()
            done()
        }
        cut(far + 2, at: spot, .spread)
        CATransaction.commit()
    }
    func cut(_ radius: CGFloat, at spot: CGPoint, _ motion: Motion?) {
        layer.glide("position", to: spot, nil)
        inside.glide("position", to: CGPoint(x: -spot.x, y: -spot.y), nil)
        layer.glide("bounds", to: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), motion)
        layer.glide("cornerRadius", to: radius, motion)
    }
    /// The whole screen, without a circle.
    private func open() {
        layer.glide("cornerRadius", to: 0 as CGFloat, nil)
        layer.glide("bounds", to: CGRect(origin: .zero, size: size), nil)
        layer.glide("position", to: CGPoint(x: size.width / 2, y: size.height / 2), nil)
        inside.glide("position", to: CGPoint.zero, nil)
    }
}
