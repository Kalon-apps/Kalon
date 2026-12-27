import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// A panel on a canvas of its own in a window nobody sees, with its bar at the top.
@MainActor final class SeenPanel {
    static let canvas = CGRect(x: 0, y: 0, width: 900, height: 600)
    let window: NSPanel, stage: PanelStage
    init(_ text: String = "", canvas: CGRect = SeenPanel.canvas) throws {
        Rehearsal.unseen = true
        #expect(Project.ready)
        let config = Config(user: try Toml.parse(text), dir: URL(fileURLWithPath: "/tmp"))
        Motion.use(config)
        let bar = CGRect(x: 0, y: canvas.maxY, width: canvas.width, height: 32)
        let request = PanelRequest(kind: "shelf", anchor: .zero, bar: bar, edge: "top")
        stage = PanelStage(frame: canvas, .init(request), canvas: canvas, PanelLook(config, Theme(config: config))) {}
        window = NSPanel(contentRect: canvas, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = stage
        Rehearsal.hide(window)
    }
    func show(_ width: CGFloat = 320, _ height: CGFloat = 240, at x: CGFloat = 450) {
        stage.show(AnyView(Color.gray.frame(width: width, height: height)), at: CGRect(x: x - 20, y: SeenPanel.canvas.maxY, width: 40, height: 32))
    }
    /// Every layer, masks included, in the order they are drawn.
    var layers: [CALayer] {
        var seen: [CALayer] = []
        func all(_ layer: CALayer) {
            guard !seen.contains(where: { $0 === layer }) else { return }
            seen.append(layer)
            layer.mask.map(all)
            layer.sublayers?.forEach(all)
        }
        /// A view's layer may not be in the one above it before macOS has drawn once.
        func views(_ view: NSView) {
            view.layer.map(all)
            view.subviews.forEach(views)
        }
        views(stage)
        return seen
    }
    var animations: [(layer: CALayer, key: String, move: CAAnimation)] {
        layers.flatMap { layer in (layer.animationKeys() ?? []).sorted().compactMap { key in layer.animation(forKey: key).map { (layer, key, $0) } } }
    }
    func moves(_ key: String) -> [CAAnimation] { animations.filter { $0.key == key }.map(\.move) }
    /// What an animation says, without anything that depends on the screen.
    var told: [String] {
        func number(_ x: CGFloat) -> String { String(format: "%g", (Double(x) * 100).rounded() / 100 + 0) }
        func value(_ any: Any?) -> String {
            if let point = any as? CGPoint { return "(\(number(point.x)),\(number(point.y)))" }
            if let amount = any as? NSNumber { return number(CGFloat(amount.doubleValue)) }
            if let any, CFGetTypeID(any as CFTypeRef) == CGPath.typeID {
                let box = (any as! CGPath).boundingBox
                return "\(number(box.width))x\(number(box.height))"
            }
            return "-"
        }
        return animations.compactMap { _, key, move in
            guard let move = move as? CABasicAnimation, let timing = move.timingFunction else { return nil }
            var a: [Float] = [0, 0]
            var b: [Float] = [0, 0]
            timing.getControlPoint(at: 1, values: &a)
            timing.getControlPoint(at: 2, values: &b)
            let curve = [a[0], a[1], b[0], b[1]].map { number(CGFloat($0)) }.joined(separator: " ")
            return "\(key) \(number(CGFloat(move.duration))) [\(curve)] \(value(move.fromValue))>\(value(move.toValue))"
                + (move.isAdditive ? " added" : "") + (move.isRemovedOnCompletion ? "" : " stays")
        }.sorted()
    }
}

/// The movement Kalon has had all along, written down: no other style may change it by a frame.
@MainActor @Suite(.serialized) struct TheUsualMovement {
    @Test func opensChangesAndLeavesAsBefore() throws {
        let panel = try SeenPanel()
        panel.show()
        #expect(panel.animations.count == 5 && panel.animations.allSatisfy { $0.move is CABasicAnimation })
        let open = panel.told
        #expect(
            open == [
                "blend 0.2 [0.34 0.8 0.34 1] 0>1",
                "path 0.5 [0.38 1.21 0.22 1] 320x0>348x240",
                "path 0.5 [0.38 1.21 0.22 1] 320x0>348x240",
                "shadowPath 0.5 [0.38 1.21 0.22 1] 320x0>348x240",
                "slide 0.5 [0.38 1.21 0.22 1] (0,240)>(0,0) added",
            ])
        panel.layers.forEach { $0.removeAllAnimations() }
        panel.stage.leave {}
        #expect(
            panel.told == [
                "blend 0.3 [0.3 0 0.2 1] 1>0 stays",
                "path 0.3 [0.3 0 0.2 1] 348x240>320x0",
                "path 0.3 [0.3 0 0.2 1] 348x240>320x0",
                "shadowPath 0.3 [0.3 0 0.2 1] 348x240>320x0",
                "slide 0.3 [0.3 0 0.2 1] (0,0)>(0,240) added stays",
            ])
    }
}
