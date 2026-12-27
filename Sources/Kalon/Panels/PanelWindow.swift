import SwiftUI

/// Where panels happen: a see-through sheet from the bar to the far side of the screen. Only the panel on it is seen and takes clicks.
///
/// The panel itself is a few layers whose outline changes. macOS moves those in its own program, so the movement stays smooth
/// even while the content is still being made.
final class PanelWindow: NSPanel {
    private let stage: PanelStage
    /// Whether another panel can take over from this one.
    let place: Place
    struct Place: Equatable {
        let bar: CGRect, edge: String, others: [Standing]
        init(_ request: PanelRequest) {
            bar = request.bar
            edge = request.edge
            others = request.bars.filter { $0.frame != request.bar }
        }
    }

    init(_ place: Place, outside: @escaping () -> Void) {
        self.place = place
        let look = PanelLook(Skin.config, Skin.theme)
        let frame = Self.canvas(place, look)
        stage = PanelStage(frame: NSRect(origin: .zero, size: frame.size), place, canvas: frame, look, outside)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Kalon panel"
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        level = .popUpMenu
        hasShadow = false  // its own, which moves with it
        alphaValue = look.opacity
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        becomesKeyOnlyIfNeeded = true
        contentView = stage
        Rehearsal.hide(self)
    }
    /// Only a text field makes it take the keyboard, so typing elsewhere goes on undisturbed.
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frame: NSRect, to: NSScreen?) -> NSRect { frame }

    private static func canvas(_ place: Place, _ look: PanelLook) -> NSRect {
        let bar = place.bar
        let all = (NSScreen.screens.first { $0.frame.intersects(bar) } ?? NSScreen.main)?.frame ?? .zero
        let over = look.attached ? look.lineWidth : 0
        switch place.edge {
        case "bottom": return NSRect(x: all.minX, y: bar.maxY - over, width: all.width, height: all.maxY - bar.maxY + over)
        case "left": return NSRect(x: bar.maxX - over, y: all.minY, width: all.maxX - bar.maxX + over, height: all.height)
        case "right": return NSRect(x: all.minX, y: all.minY, width: bar.minX + over - all.minX, height: all.height)
        default: return NSRect(x: all.minX, y: all.minY, width: all.width, height: bar.minY + over - all.minY)
        }
    }

    /// Puts something in the panel. What was there before gives way, and the panel moves and grows to fit.
    func show(_ content: AnyView, at anchor: CGRect) {
        stage.show(content, at: anchor)
        orderFrontRegardless()
    }
    /// Takes a panel that is still on its way back into the bar. Only a spring can turn around without a jump.
    func comesBack() -> Bool {
        guard contentView != nil, PanelStyle.current != nil else { return false }
        ignoresMouseEvents = false
        Rehearsal.hide(self)
        return true
    }
    func leave() {
        ignoresMouseEvents = true
        stage.leave { [self] in
            orderOut(nil)
            contentView = nil
        }
    }
}

final class PanelStage: NSView {
    private let place: PanelWindow.Place, outside: () -> Void
    let canvas: NSRect, look: PanelLook, side: PanelShape.Side
    let shade = CAShapeLayer(), body = CAShapeLayer(), rim = CAShapeLayer(), hole = CAShapeLayer()
    private let inside = NSView()
    private(set) var glass: NSVisualEffectView?, host: Host?, anchor = CGRect.zero
    var shape: PanelShape?
    private var changed = 0.0, arriving = false
    /// For the styles that are springs: the way the shape is on and since when, the shape the content was laid out for, whether it is
    /// still coming out of the bar, and content that follows behind.
    var flight: PanelFlight?, began = 0.0, boxed: PanelShape?, emerging = false, followed: (host: Host, began: Double, style: PanelStyle)?
    var clock: () -> CFTimeInterval = CACurrentMediaTime
    /// Each arrival and leaving has a number, so that a panel that came back is not taken away.
    private var turn = 0

    final class Host: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }
    }

    init(frame: NSRect, _ place: PanelWindow.Place, canvas: NSRect, _ look: PanelLook, _ outside: @escaping () -> Void) {
        self.place = place
        self.canvas = canvas
        self.look = look
        self.outside = outside
        side = .init(edge: place.edge, canvas: canvas.size)
        super.init(frame: frame)
        wantsLayer = true
        if look.blur {
            let new = NSVisualEffectView()
            new.material = .hudWindow
            new.state = .active
            addSubview(new)
            glass = new
        }
        let back = NSView(frame: bounds)
        back.wantsLayer = true
        addSubview(back)
        if look.shadow {
            shade.shadowOpacity = 0.28
            shade.shadowRadius = 16
            shade.shadowOffset = CGSize(width: 0, height: -5)
            back.layer!.addSublayer(shade)
        }
        body.fillColor = look.fill.cgColor
        back.layer!.addSublayer(body)
        inside.frame = bounds
        inside.wantsLayer = true
        inside.layer!.mask = hole
        addSubview(inside)
        rim.fillColor = nil
        rim.strokeColor = look.line.cgColor
        rim.lineWidth = look.lineWidth
        let front = NSView(frame: bounds)
        front.wantsLayer = true
        front.layer!.addSublayer(rim)
        addSubview(front)
        for layer in [shade, body, rim, hole] { layer.frame = bounds }
    }
    required init?(coder: NSCoder) { nil }

    /// The empty part lets clicks through by itself. What is left of it is the shadow.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let shape, shape.outline(on: side).contains(point) else { return self }
        return host?.hitTest(point) ?? self
    }
    override func mouseDown(with event: NSEvent) {
        if let shape, !shape.outline(on: side).contains(event.locationInWindow) { outside() }
    }

    // MARK: content
    func show(_ content: AnyView, at anchor: CGRect) {
        self.anchor = anchor
        let old = host
        let new = Host(rootView: AnyView(EmptyView()))
        new.rootView = AnyView(
            content.fixedSize().onGeometryChange(for: CGSize.self, of: \.size) { [weak self, weak new] in if let new { self?.fit(new, $0) } })
        new.wantsLayer = true
        host = new
        inside.addSubview(new)
        let size = new.fittingSize
        new.sizingOptions = []  // from here on this view decides
        let next = look.shape(size, anchor: anchor, bar: place.bar, canvas: canvas, side: side, clearOf: place.others)
        if shape == nil, PanelStyle.current == nil { draw(next.folded, nil) }
        new.frame = next.box(on: side)
        arriving = true
        new.layoutSubtreeIfNeeded()  // everything is ready before anything moves
        arriving = false
        turn += 1
        if let style = PanelStyle.current { return spring(new, after: old, to: next, style) }
        let from = shape
        shape = next
        boxed = next
        draw(next, .place)
        // It comes out of the bar, or from where the panel was.
        if let from, old != nil { slide(new, by: distance(from, next)) } else { slide(new, by: distance(next.folded, next, sliding: true)) }
        blend(new, from: 0, to: 1, .fade)
        if let old, let from {
            slide(old, by: .zero, to: distance(next, from))
            blend(old, from: 1, to: 0, .fade)
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.fade.seconds) { old.removeFromSuperview() }
        }
    }
    /// The content became larger or smaller.
    private func fit(_ from: Host, _ size: CGSize) {
        // While content arrives it may say its size already. A spring would take that for a change of its own.
        guard from === host, !(arriving && PanelStyle.current != nil), let shape, size.width > 1, size.height > 1 else { return }
        let next = look.shape(size, anchor: anchor, bar: place.bar, canvas: canvas, side: side, clearOf: place.others)
        guard next != shape else { return }
        // Something in it that grows by itself reports every step. Those are followed; a movement of a movement would lag behind.
        let now = CACurrentMediaTime()
        let steps = now - changed < 0.06
        changed = now
        from.frame = next.box(on: side)
        // A spring goes on towards a new goal without a jolt, also step by step.
        if let style = PanelStyle.current, !steps || moving { return spring(from, resizedTo: next, style) }
        self.shape = next
        boxed = next
        draw(next, steps ? nil : .place)
        if !steps { slide(from, by: distance(shape, next)) }
    }
    func leave(_ done: @escaping () -> Void) {
        guard let shape, let host else { return done() }
        let still = Motion.still, style = PanelStyle.current
        turn += 1
        let mine = turn
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in if self?.turn == mine { done() } }
        if still {
            blend(self, from: 1, to: 0, .fade)
        } else if let style, style.fades {
            blend(self, from: 1, to: 0, Motion(x1: Motion.leave.x1, y1: Motion.leave.y1, x2: Motion.leave.x2, y2: Motion.leave.y2, time: 0.15))
        } else if let style {
            springAway(style)
        } else {
            draw(shape.folded, .leave)
            slide(host, by: .zero, to: distance(shape.folded, shape, sliding: true), .leave)
            blend(host, from: 1, to: 0, .leave)
            if shape.hollow == 0 { blend(self, from: 1, to: 0, .leave) }
        }
        CATransaction.commit()
        self.shape = nil
    }

    // MARK: movement
    /// How far content that belongs to one shape is from its place in another.
    func distance(_ a: PanelShape, _ b: PanelShape, sliding: Bool = false) -> CGPoint {
        let one = a.box(on: side)
        let two = b.box(on: side)
        // What slides out of the bar is held at its far end; what changes size, at the bar.
        let u = side.vertical ? one.midY - two.midY : one.midX - two.midX
        let v = !sliding ? 0 : (a.hollow > 0 ? a.depth - b.depth : a.lift - b.lift)
        let zero = side.point(0, 0)
        let there = side.point(u, v)
        return CGPoint(x: there.x - zero.x, y: there.y - zero.y)
    }
    func draw(_ shape: PanelShape, _ motion: Motion?) {
        flight = nil
        let outline = shape.outline(on: side)
        let motion = Motion.still ? nil : motion
        for layer in [body, hole] { layer.glide("path", to: outline, motion) }
        if look.shadow { shade.glide("shadowPath", to: outline, motion) }
        if look.lineWidth > 0 { rim.glide("path", to: shape.rim(on: side, width: look.lineWidth), motion) }
        if let glass { draw(glass, shape, motion) }
    }
    /// Moves a view's picture without moving the view, so clicks already count where it is going.
    private func slide(_ view: NSView, by from: CGPoint, to: CGPoint = .zero, _ motion: Motion = .place) {
        guard !Motion.still, from != to, let layer = view.layer else { return }
        var from = from
        // Caught in the middle of a movement, it goes on from there.
        if layer.animation(forKey: "slide") != nil, let now = layer.presentation()?.position {
            from = CGPoint(x: now.x - layer.position.x, y: now.y - layer.position.y)
        }
        let move = CABasicAnimation(keyPath: "position")
        move.isAdditive = true
        move.fromValue = from
        move.toValue = to
        play(move, motion, on: layer, "slide")
    }
    func blend(_ view: NSView, from: Float, to: Float, _ motion: Motion) {
        guard let layer = view.layer else { return }
        let start = layer.animation(forKey: "blend") == nil ? from : layer.presentation()?.opacity ?? from
        let move = CABasicAnimation(keyPath: "opacity")
        move.fromValue = start
        move.toValue = to
        play(move, motion, on: layer, "blend")
    }
    private func play(_ move: CABasicAnimation, _ motion: Motion, on layer: CALayer, _ key: String) {
        move.duration = motion.seconds
        move.timingFunction = motion.timing
        move.fillMode = .both
        // The last picture stays until the window is gone. Everything else ends where the layer already is.
        move.isRemovedOnCompletion = self.leaving(move)
        layer.add(move, forKey: key)
    }
    private func leaving(_ move: CABasicAnimation) -> Bool { !((move.toValue as? Float) == 0 || (move.toValue as? CGPoint).map { $0 != .zero } ?? false) }

    /// Blurred glass is no layer of ours: macOS cuts it with a picture that stretches between its corners.
    private func draw(_ glass: NSVisualEffectView, _ shape: PanelShape, _ motion: Motion?) {
        let box = glassBox(shape)
        if glass.maskImage == nil { glass.maskImage = cut(shape) }
        guard let motion else {
            glass.frame = box
            return
        }
        NSAnimationContext.runAnimationGroup {
            $0.duration = motion.seconds
            $0.timingFunction = motion.timing
            glass.animator().frame = box
        }
    }
    func glassBox(_ shape: PanelShape) -> CGRect {
        let h = min(shape.hollow, shape.depth / 2)
        let near = shape.hollow > 0 ? shape.overlap : shape.lift
        return side.box(shape.start - h...shape.end + h, (shape.hollow > 0 ? 0 : near)...max(near + shape.depth, 1))
    }
    func cut(_ shape: PanelShape) -> NSImage {
        let r = shape.radius
        let h = shape.hollow
        let long = 2 * (r + h) + 4
        let deep = 2 * max(r, h) + 4 + shape.overlap
        let size = side.vertical ? CGSize(width: deep, height: long) : CGSize(width: long, height: deep)
        let small = PanelShape(start: h, end: long - h, depth: deep - shape.overlap, radius: r, hollow: h, overlap: shape.overlap)
        let image = NSImage(size: size, flipped: false) { [side] _ in
            let context = NSGraphicsContext.current!.cgContext
            context.addPath(small.outline(on: .init(edge: side.edge, canvas: size)))
            context.fillPath()
            return true
        }
        let a = (long - 2) / 2
        let b = (deep - 2) / 2
        image.capInsets = side.vertical ? NSEdgeInsets(top: a, left: b, bottom: a, right: b) : NSEdgeInsets(top: b, left: a, bottom: b, right: a)
        image.resizingMode = .stretch
        return image
    }
}
