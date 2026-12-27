import AppKit

/// The hollow corners of a bar, in a window of their own that lies over it and moves with it. Only decoration: every click
/// goes through, and the bar's window, with all that is in it, stays as it is. The line around bar and corners is drawn here
/// too, in one piece.
final class CurveWindow: NSPanel {
    init(_ curve: EdgeCurve, _ look: Look) {
        super.init(contentRect: curve.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Kalon corners"
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        hasShadow = false
        ignoresMouseEvents = true
        let config = look.config
        let all = NSView(frame: NSRect(origin: .zero, size: curve.frame.size))
        all.wantsLayer = true
        if config.flag("bar", "blur") {
            for piece in curve.pieces { all.addSubview(Self.glass(curve, piece.offsetBy(dx: -curve.frame.minX, dy: -curve.frame.minY))) }
        }
        let drawn = NSView(frame: all.bounds)
        drawn.wantsLayer = true
        func add(_ path: CGPath, _ color: NSColor) {
            let layer = CAShapeLayer()
            layer.frame = drawn.bounds
            layer.path = path
            layer.fillColor = color.cgColor
            drawn.layer!.addSublayer(layer)
        }
        add(curve.fill, look.theme.color(config.str("bar", "background"), config.num("bar", "background_opacity")))
        let edge = look.theme.color(config.str("bar", "border"))
        if edge.alphaComponent > 0, config.num("bar", "border_width") > 0 { add(curve.line(config.num("bar", "border_width")), edge) }
        all.addSubview(drawn)
        contentView = all
    }
    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ frame: NSRect, to: NSScreen?) -> NSRect { frame }

    /// Blurred glass in the shape of one corner.
    private static func glass(_ curve: EdgeCurve, _ box: CGRect) -> NSView {
        let glass = NSVisualEffectView(frame: box)
        glass.material = .hudWindow
        glass.state = .active
        glass.maskImage = NSImage(size: box.size, flipped: false) { _ in
            let context = NSGraphicsContext.current!.cgContext
            context.translateBy(x: -box.minX, y: -box.minY)
            context.addPath(curve.fill)
            context.fillPath()
            return true
        }
        return glass
    }
}
