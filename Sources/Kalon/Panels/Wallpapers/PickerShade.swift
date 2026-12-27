import AppKit

/// The shadow of a small picker, in a window of its own below it: macOS blurs what is behind the picker's window wherever that holds
/// any colour, and a shadow in the same one would lie in a blurred ring.
final class PickerShade: NSWindow {
    private static let spread: CGFloat = 44
    private let shade = CALayer()

    /// `card` is on the screen.
    init(_ card: CGRect, radius: CGFloat, below picker: NSWindow) {
        super.init(contentRect: card.insetBy(dx: -Self.spread, dy: -Self.spread), styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = "Kalon wallpapers, shadow"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        (level, collectionBehavior, alphaValue) = (picker.level, picker.collectionBehavior, picker.alphaValue)
        let view = NSView(frame: CGRect(origin: .zero, size: frame.size)), ring = CAShapeLayer()
        view.wantsLayer = true
        for layer in [shade, ring] { layer.frame = view.bounds }
        let edge = CGPath(
            roundedRect: view.bounds.insetBy(dx: Self.spread, dy: Self.spread), cornerWidth: radius, cornerHeight: radius, transform: nil)
        // As below the other panels.
        (shade.shadowPath, shade.shadowOpacity, shade.shadowRadius, shade.shadowOffset) = (edge, 0.28, 16, CGSize(width: 0, height: -5))
        // Nothing of it behind the card, which one can see through.
        let around = CGMutablePath()
        around.addRect(view.bounds)
        around.addPath(edge)
        (ring.path, ring.fillRule) = (around, .evenOdd)
        shade.mask = ring
        view.layer!.addSublayer(shade)
        contentView = view
        Rehearsal.hide(self)
        picker.addChildWindow(self, ordered: .below)
    }
    func swell(from: CGFloat, to: CGFloat, _ motion: Motion) { shade.swell(from: from, to: to, motion, around: shade.position) }
}

extension CALayer {
    /// Grows or shrinks around a point of the layer it lies in, so that several can do so as one.
    func swell(from: CGFloat, to: CGFloat, _ motion: Motion, around point: CGPoint) {
        let (x, y) = (point.x - position.x, point.y - position.y)
        func size(_ scale: CGFloat) -> NSValue {
            NSValue(caTransform3D: CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), scale, scale, 1), -x, -y, 0))
        }
        let move = CABasicAnimation(keyPath: "transform")
        (move.fromValue, move.toValue, move.duration, move.timingFunction) = (size(from), size(to), motion.seconds, motion.timing)
        if to != 1 { (move.fillMode, move.isRemovedOnCompletion) = (.both, false) }  // the window goes with it
        add(move, forKey: "swell")
    }
}
