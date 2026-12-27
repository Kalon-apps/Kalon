import SwiftUI

/// The movement of the styles that are springs. The whole way is worked out when it starts and handed to Core Animation,
/// which draws it by itself. Nothing is done while it moves.
extension PanelStage {
    /// Where the shape is now and how fast, also in the middle of a movement. nil when there is none.
    var current: (shape: PanelShape, speed: PanelFlight.Speed)? {
        if let flight { return flight.at(clock() - began) }
        return shape.map { ($0, .init()) }
    }
    var moving: Bool { flight.map { clock() - began < $0.seconds } ?? false }

    /// The shape a panel has as it comes out of the bar, or goes back into it.
    private func hidden(_ shape: PanelShape, _ style: PanelStyle) -> PanelShape {
        var hidden = shape.folded
        guard style.narrow < 1 else { return hidden }
        let width = (shape.end - shape.start) * style.narrow
        let widget = side.vertical ? anchor.midY - canvas.minY : anchor.midX - canvas.minX
        hidden.start = max(shape.start, min(widget - width / 2, shape.end - width))
        hidden.end = hidden.start + width
        return hidden
    }

    /// Puts new content in, coming out of the bar or taking over from what is there.
    func spring(_ new: Host, after old: Host?, to next: PanelShape, _ style: PanelStyle) {
        // One that only fades and is called back fades back in as it was, and then changes.
        let start = current ?? (style.fades ? boxed ?? next : hidden(next, style), .init())
        let before = boxed
        emerging = !style.fades && (shape == nil || emerging && moving)
        // Back before it had gone.
        if layer?.animation(forKey: "blend") != nil { blend(self, from: 1, to: 1, .fade) }
        shape = next
        boxed = next
        let trailing = followed
        followed = style.lag > 0 ? (new, clock(), style) : nil
        fly(start, to: next, style)
        carry(new, in: next)
        if let old, let before {
            carry(old, in: before, stays: true, trailing: trailing)
            blend(old, from: 1, to: 0, .fade)
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.fade.seconds) { old.removeFromSuperview() }
        }
        if style.fades, old == nil { blend(self, from: 0, to: 1, .fade) }
        if followed == nil { blend(new, from: 0, to: 1, .fade) } else { comeForward(new) }
    }
    /// The same content, larger or smaller.
    func spring(_ host: Host, resizedTo next: PanelShape, _ style: PanelStyle) {
        guard let start = current else { return }
        emerging = emerging && moving
        shape = next
        boxed = next
        fly(start, to: next, style)
        carry(host, in: next)
    }
    /// Goes back into the bar, from wherever it has got to.
    func springAway(_ style: PanelStyle) {
        guard let start = current, let shape, let host, let box = boxed else { return }
        emerging = true
        // Content that was still on its way forward goes on so, while it fades from as clear as it had got.
        var clear: Float = 1
        if let followed, followed.host === host {
            let time = clock() - followed.began - followed.style.lag * Motion.pace
            clear = time > 0 ? Float(min(1, Self.follow(followed.style).at(time).value)) : 0
        }
        fly(start, to: hidden(shape, style), style, leaving: true)
        carry(host, in: box, stays: true)
        let time = (flight?.seconds ?? 0) / Motion.pace
        let fade = Motion(x1: Motion.leave.x1, y1: Motion.leave.y1, x2: Motion.leave.x2, y2: Motion.leave.y2, time: time)
        blend(host, from: clear, to: 0, fade)
        if shape.hollow == 0 { blend(self, from: 1, to: 0, fade) }
    }

    private func fly(_ start: (shape: PanelShape, speed: PanelFlight.Speed), to goal: PanelShape, _ style: PanelStyle, leaving: Bool = false) {
        guard start.shape != goal || start.speed != .init() else { return draw(goal, nil) }  // nowhere to go
        let new = PanelFlight(from: start.shape, start.speed, to: goal, style, leaving: leaving)
        flight = new
        began = clock()
        let shapes = new.shapes
        let outlines = shapes.map { $0.outline(on: side) }
        for layer in [body, hole] { frames(layer, "path", outlines, new.seconds) }
        if look.shadow { frames(shade, "shadowPath", outlines, new.seconds) }
        if look.lineWidth > 0 { frames(rim, "path", shapes.map { $0.rim(on: side, width: look.lineWidth) }, new.seconds) }
        if let glass { move(glass, through: shapes, new.seconds) }
    }
    /// The content is held by the shape: at its far end while it comes out of the bar, at the bar while it changes.
    private func carry(_ host: Host, in box: PanelShape, stays: Bool = false, trailing: (host: Host, began: Double, style: PanelStyle)? = nil) {
        guard let flight, let layer = host.layer else { return }
        var back = CGPoint.zero
        var follow: Spring?
        var since = 0.0
        if let followed = trailing ?? followed, followed.host === host {
            let there = side.point(0, -followed.style.behind), zero = side.point(0, 0)
            back = CGPoint(x: there.x - zero.x, y: there.y - zero.y)
            follow = Self.follow(followed.style)
            since = clock() - followed.began - followed.style.lag * Motion.pace
        }
        var seconds = flight.seconds
        if let follow, !stays { while seconds < 2.5, !follow.rests(seconds + since, within: 0.01) { seconds += 1 / PanelFlight.rate } }
        let count = Int((seconds * PanelFlight.rate).rounded())
        let offsets = (0...count).map { frame -> CGPoint in
            let time = Double(frame) / PanelFlight.rate
            let shape = time >= flight.seconds || frame == count ? flight.goal : flight.at(time).shape
            var offset = distance(shape, box, sliding: emerging)
            if let follow, stays || frame < count {
                let rest = 1 - (time + since > 0 ? follow.at(time + since).value : 0)
                offset.x += back.x * rest
                offset.y += back.y * rest
            }
            return offset
        }
        layer.removeAnimation(forKey: "slide")
        guard offsets.contains(where: { $0 != .zero }) else { return }
        let move = keyframes("position", offsets.map { NSValue(point: $0) }, seconds, on: layer)
        move.isAdditive = true
        move.isRemovedOnCompletion = !stays
        layer.add(move, forKey: "slide")
    }
    private static func follow(_ style: PanelStyle) -> Spring { Spring(from: 0, to: 1, response: style.follow * Motion.pace) }
    /// The content follows the shape a moment later, growing and clearing as it arrives.
    private func comeForward(_ host: Host) {
        guard let followed, let layer = host.layer else { return }
        let spring = Self.follow(followed.style), lag = followed.style.lag * Motion.pace
        var seconds = lag
        while seconds < 2.5, !spring.rests(seconds - lag, within: 0.005) { seconds += 1 / PanelFlight.rate }
        let count = Int((seconds * PanelFlight.rate).rounded())
        let arrived = (0...count).map { frame -> Double in
            let time = Double(frame) / PanelFlight.rate - lag
            return frame == count ? 1 : time > 0 ? spring.at(time).value : 0
        }
        // A view's layer is held by a corner, so growing about the middle also takes a shift.
        let shift = CGPoint(x: layer.bounds.width * (0.5 - layer.anchorPoint.x), y: layer.bounds.height * (0.5 - layer.anchorPoint.y))
        let sizes = arrived.map { part -> NSValue in
            let size = followed.style.small + (1 - followed.style.small) * part
            return NSValue(caTransform3D: CATransform3D(m11: size, m12: 0, m13: 0, m14: 0, m21: 0, m22: size, m23: 0, m24: 0, m31: 0, m32: 0, m33: 1, m34: 0,
                m41: shift.x * (1 - size), m42: shift.y * (1 - size), m43: 0, m44: 1))
        }
        if followed.style.small < 1 { layer.add(keyframes("transform", sizes, seconds, on: layer), forKey: "grow") }
        layer.add(keyframes("opacity", arrived.map { NSNumber(value: $0) }, seconds, on: layer), forKey: "blend")
    }

    private func keyframes(_ key: String, _ values: [Any], _ seconds: Double, on layer: CALayer) -> CAKeyframeAnimation {
        let move = CAKeyframeAnimation(keyPath: key)
        move.values = values
        move.duration = seconds
        // By the same clock that says where it is when it is caught.
        move.beginTime = layer.convertTime(began, from: nil)
        move.fillMode = .both
        return move
    }
    private func frames(_ layer: CAShapeLayer, _ key: String, _ values: [CGPath], _ seconds: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setValue(values.last, forKey: key)
        CATransaction.commit()
        layer.add(keyframes(key, values, seconds, on: layer), forKey: key)
    }
    /// The blur is a view that macOS moves itself. It gets the same steps as the shape.
    private func move(_ glass: NSVisualEffectView, through shapes: [PanelShape], _ seconds: Double) {
        let boxes = shapes.map(glassBox)
        if glass.maskImage == nil { glass.maskImage = cut(shapes[shapes.count - 1]) }
        glass.frame = boxes[0]
        let origin = CAKeyframeAnimation(), size = CAKeyframeAnimation()
        origin.values = boxes.map { NSValue(point: $0.origin) }
        size.values = boxes.map { NSValue(size: $0.size) }
        glass.animations = ["frameOrigin": origin, "frameSize": size]
        NSAnimationContext.runAnimationGroup {
            $0.duration = seconds
            $0.timingFunction = CAMediaTimingFunction(name: .linear)
            glass.animator().frame = boxes[boxes.count - 1]
        }
        glass.animations = [:]
    }
}
