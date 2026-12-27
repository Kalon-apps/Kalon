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
    /// Back to how things move when nobody says anything.
    static func rest() { Motion.use(Config(user: [:], dir: URL(fileURLWithPath: "/tmp"))) }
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
        defer { SeenPanel.rest() }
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
        panel.show(250, 180, at: 300)
        // Another panel in its place: the shape and both contents, as Kalon has done it until now.
        #expect(
            panel.told == [
                "blend 0.2 [0.34 0.8 0.34 1] 0>1",
                "blend 0.2 [0.34 0.8 0.34 1] 1>0 stays",
                "path 0.5 [0.38 1.21 0.22 1] 278x180>278x180",
                "path 0.5 [0.38 1.21 0.22 1] 278x180>278x180",
                "shadowPath 0.5 [0.38 1.21 0.22 1] 278x180>278x180",
                "slide 0.5 [0.38 1.21 0.22 1] (150,0)>(0,0) added",
            ])
        panel.layers.forEach { $0.removeAllAnimations() }
        panel.show()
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

private let styles = PanelStyle.all.keys.sorted()
private let open = PanelShape(start: 290, end: 610, depth: 300, radius: 14, hollow: 14)
private let smaller = PanelShape(start: 350, end: 550, depth: 180, radius: 14, hollow: 14)

/// The springs by themselves: what they promise, whatever draws them.
@MainActor @Suite(.serialized) struct SpringsOfThePanels {
    private func numbers(_ s: PanelShape) -> [Double] { [s.start, s.end, s.depth, s.lift].map(Double.init) }
    /// How far past its goal any number goes, as a part of the way it had to go.
    private func past(_ flight: PanelFlight, from: PanelShape) -> Double {
        let a = numbers(from), b = numbers(flight.goal)
        return stride(from: 0, through: flight.seconds, by: 0.001).map { time in
            zip(numbers(flight.at(time).shape), zip(a, b)).map { now, way in
                let length = way.1 - way.0
                return abs(length) < 1 ? 0 : (now - way.1) / length
            }.max()!
        }.max()!
    }
    /// The same in points.
    private func points(_ flight: PanelFlight, from: PanelShape) -> Double {
        let a = numbers(from), b = numbers(flight.goal)
        var all: [Double] = [0]
        for time in stride(from: 0, through: flight.seconds, by: 0.001) {
            let now = numbers(flight.at(time).shape)
            for i in 0..<4 {
                let sign: Double = b[i] < a[i] ? -1 : 1
                all.append((now[i] - b[i]) * sign)
            }
        }
        print("past \(all.max()!)")
        return all.max()!
    }
    private func ways(_ style: PanelStyle) -> [(PanelShape, PanelShape, Bool)] {
        var folded = open.folded
        (folded.start, folded.end) = (400, 400 + 320 * style.narrow)
        return [(folded, open, false), (open, smaller, false), (smaller, open, false), (open, folded, true)]
    }

    @Test(arguments: styles.filter { $0 != "custom" }) func nothingGoesPastItsPlace(_ name: String) {
        let style = PanelStyle.all[name]!
        for (from, to, leaving) in ways(style) {
            #expect(past(PanelFlight(from: from, to: to, style, leaving: leaving, pace: 1), from: from) <= 0.01)
        }
    }
    @Test func thePersonsOwnDampingMaySwing() {
        var style = PanelStyle.all["custom"]!
        style.damping = 0.5
        #expect(past(PanelFlight(from: open.folded, to: open, style, pace: 1), from: open.folded) > 0.1)
    }
    @Test(arguments: styles) func caughtHalfwayItGoesOnAtTheSameSpeed(_ name: String) {
        let style = PanelStyle.all[name]!
        let first = PanelFlight(from: open.folded, to: open, style, pace: 1)
        for time in [0.02, 0.08, 0.15, 0.3] {
            let caught = first.at(time)
            for (goal, leaving) in [(smaller, false), (open.folded, true), (open, false)] {
                let next = PanelFlight(from: caught.shape, caught.speed, to: goal, style, leaving: leaving, pace: 1)
                let now = next.at(0), soon = next.at(0.0001)
                #expect(zip(numbers(now.shape), numbers(caught.shape)).allSatisfy { abs($0 - $1) < 0.001 })
                #expect(now.speed == caught.speed)
                // What it says its speed is, is how it moves.
                #expect(abs(Double(soon.shape.depth - now.shape.depth) / 0.0001 - caught.speed.depth) < 0.02 * abs(caught.speed.depth) + 20)
                // Sent elsewhere while it moves fast, it may pass the new place by a little, never by much of the panel.
                if !leaving { #expect(points(next, from: caught.shape) <= 12, "\(name) at \(time)") }
            }
        }
    }
    @Test(arguments: styles) func leavingIsQuickerThanArriving(_ name: String) {
        let style = PanelStyle.all[name]!
        let folded = ways(style)[0].0
        let coming = PanelFlight(from: folded, to: open, style, pace: 1), going = PanelFlight(from: open, to: folded, style, leaving: true, pace: 1)
        #expect(going.seconds < coming.seconds)
        #expect(coming.shapes.last == open && going.shapes.last == folded)
        #expect(coming.shapes.count == Int((coming.seconds * PanelFlight.rate).rounded()) + 1 && coming.shapes.count < 302)
    }
    @Test func theTimeSettingScalesThem() {
        let style = PanelStyle.all["smooth"]!
        let one = PanelFlight(from: open.folded, to: open, style, pace: 1), two = PanelFlight(from: open.folded, to: open, style, pace: 2)
        #expect(abs(two.seconds - 2 * one.seconds) < 0.03)
    }
}

/// The same on the layers that are drawn.
@MainActor @Suite(.serialized) struct StylesOfThePanels {
    private let line = "[bar]\nborder = \"primary\"\nborder_width = 2\nblur = true\n"
    private func panel(_ style: String, _ more: String = "") throws -> SeenPanel {
        try SeenPanel(line + "[panel]\nstyle = \"\(style)\"\n" + more)
    }
    private func paths(_ layer: CALayer, _ key: String = "path") throws -> [CGPath] {
        let move = try #require(layer.animation(forKey: key) as? CAKeyframeAnimation)
        return move.values!.map { $0 as! CGPath }
    }

    @Test(arguments: styles.filter { $0 != "fade" }) func theWholeWayIsHandedOverAtOnce(_ name: String) throws {
        let panel = try panel(name)
        defer { SeenPanel.rest() }
        panel.show()
        let stage = panel.stage
        let body = try paths(stage.body)
        let hole = try paths(stage.hole), shade = try paths(stage.shade, "shadowPath")
        #expect(body.count > 20 && body == hole && body == shade)
        // The content is cut by the very same outline, so it cannot stick out.
        #expect(stage.host!.superview!.layer!.mask === stage.hole)
        #expect(try paths(stage.rim).count == body.count)
        // It ends exactly where it belongs.
        #expect(body.last == stage.shape!.outline(on: stage.side) && stage.body.path == body.last)
        let slide = try #require(stage.host!.layer!.animation(forKey: "slide") as? CAKeyframeAnimation)
        #expect((slide.values!.last as! NSValue).pointValue == .zero && slide.isAdditive)
        if name == "depth" {
            let grow = try #require(stage.host!.layer!.animation(forKey: "grow") as? CAKeyframeAnimation)
            #expect(CATransform3DIsIdentity((grow.values!.last as! NSValue).caTransform3DValue))
        }
    }
    @Test func flowComesOutNarrowAndWidens() throws {
        let panel = try panel("flow")
        defer { SeenPanel.rest() }
        panel.show()
        let body = try paths(panel.stage.body)
        #expect(body[0].boundingBox.width < body.last!.boundingBox.width * 0.6)
    }
    @Test func fadeStaysWhereItBelongs() throws {
        let panel = try panel("fade")
        defer { SeenPanel.rest() }
        panel.show()
        #expect(panel.moves("path").isEmpty && panel.moves("slide").isEmpty)
        #expect(panel.stage.body.path == panel.stage.shape!.outline(on: panel.stage.side))
        #expect(panel.stage.layer!.animation(forKey: "blend") != nil)
    }
    @Test(arguments: ["lively"] + styles) func noTimeMeansNoMovement(_ name: String) throws {
        let panel = try panel(name, "animation = 0")
        defer { SeenPanel.rest() }
        panel.show()
        panel.show(200, 100)
        panel.stage.leave {}
        #expect(panel.moves("path").isEmpty && panel.moves("shadowPath").isEmpty && panel.moves("slide").isEmpty && panel.moves("grow").isEmpty)
    }
    @Test(arguments: ["lively"] + styles) func leavesQuickerThanItComes(_ name: String) throws {
        let panel = try panel(name)
        defer { SeenPanel.rest() }
        func longest() -> Double { panel.animations.map(\.move.duration).max() ?? 0 }
        panel.show()
        let coming = longest()
        panel.layers.forEach { $0.removeAllAnimations() }
        var time = 100.0
        panel.stage.clock = { time }
        time += 10
        panel.stage.leave {}
        #expect(longest() > 0 && longest() < coming)
    }
    @Test(arguments: styles.filter { $0 != "fade" }) func turnedRoundWhileOpeningItDoesNotJump(_ name: String) throws {
        let panel = try panel(name)
        defer { SeenPanel.rest() }
        var time = 100.0
        panel.stage.clock = { time }
        panel.show()
        time += 0.1
        let caught = try #require(panel.stage.current)
        let offset = try slide(panel, at: 0.1)
        let clear = (panel.stage.host!.layer!.animation(forKey: "blend") as? CAKeyframeAnimation).map {
            ($0.values![Int((0.1 * PanelFlight.rate).rounded())] as! NSNumber).doubleValue
        }
        panel.stage.leave {}
        let body = try paths(panel.stage.body)
        #expect(abs(body[0].boundingBox.height - caught.shape.outline(on: panel.stage.side).boundingBox.height) < 0.01)
        // It goes on downwards for a moment before it comes back.
        #expect(body[1].boundingBox.height > body[0].boundingBox.height)
        let after = try slide(panel, at: 0)
        #expect(abs(after.y - offset.y) < 0.5)
        // Content that was still clearing goes on from how clear it was, not from all of it.
        if let clear {
            let fade = try #require(panel.stage.host!.layer!.animation(forKey: "blend") as? CABasicAnimation)
            #expect(abs((fade.fromValue as! NSNumber).doubleValue - clear) < 0.05)
        }
    }
    private func slide(_ panel: SeenPanel, at time: Double) throws -> CGPoint {
        let move = try #require(panel.stage.host!.layer!.animation(forKey: "slide") as? CAKeyframeAnimation)
        return (move.values![Int((time * PanelFlight.rate).rounded())] as! NSValue).pointValue
    }
    @Test(arguments: ["smooth", "depth"]) func contentThatGivesWayMidwayDoesNotJump(_ name: String) throws {
        let panel = try panel(name)
        defer { SeenPanel.rest() }
        var time = 100.0
        panel.stage.clock = { time }
        panel.show()
        time += 0.1
        let old = try #require(panel.stage.host)
        let offset = try slide(panel, at: 0.1)
        panel.show(250, 180)
        let move = try #require(old.layer!.animation(forKey: "slide") as? CAKeyframeAnimation)
        #expect(abs((move.values![0] as! NSValue).pointValue.y - offset.y) < 0.5)
    }
    @Test func theSameContentGrowingGoesOnFromWhereItIs() throws {
        let panel = try panel("smooth")
        defer { SeenPanel.rest() }
        var time = 100.0
        panel.stage.clock = { time }
        panel.show()
        time += 0.1
        let caught = try #require(panel.stage.current)
        panel.show(360, 300)
        let body = try paths(panel.stage.body)
        #expect(abs(body[0].boundingBox.height - caught.shape.outline(on: panel.stage.side).boundingBox.height) < 0.01 && body.last == panel.stage.shape!.outline(on: panel.stage.side))
    }
    @Test func aPanelThatIsOnItsWayOutCanComeBack() async throws {
        defer { SeenPanel.rest() }
        let kept = try panel("smooth"), taken = try panel("smooth")
        var gone = (kept: false, taken: false)
        for panel in [kept, taken] {
            panel.window.orderFrontRegardless()
            panel.show()
        }
        try await Task.sleep(for: .milliseconds(120))
        Motion.use(Config(user: ["panel": ["style": "smooth"] as Kalon.Table], dir: URL(fileURLWithPath: "/tmp")))
        kept.stage.leave { gone.kept = true }
        taken.stage.leave { gone.taken = true }
        kept.show()
        // It does not start from nothing again.
        #expect(try paths(kept.stage.body)[0].boundingBox.height > 20)
        try await Task.sleep(for: .milliseconds(1200))
        #expect(!gone.kept && gone.taken)
        for panel in [kept, taken] { panel.window.orderOut(nil) }
    }
    /// macOS moves the blur itself, in steps of its own. It gets the same way as the shape, and must not fall behind.
    @Test(arguments: ["lively", "smooth", "flow"]) func theBlurStaysOnTheShape(_ name: String) async throws {
        let panel = try panel(name)
        defer {
            SeenPanel.rest()
            panel.window.orderOut(nil)
        }
        panel.window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(100))
        Motion.use(Config(user: ["panel": ["style": name] as Kalon.Table], dir: URL(fileURLWithPath: "/tmp")))
        panel.show()
        var worst = 0.0
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(12))
            let shown = panel.stage.body.presentation()?.path?.boundingBox, glass = try #require(panel.stage.glass)
            guard let shown else { continue }
            worst = max(worst, abs(Double(shown.height - glass.frame.height)))
        }
        print(String(format: "blur %@ worst %.1f pt", name, worst))
        // As far behind as today's, which is a frame or so. Without the same steps it would be a hundred points off.
        #expect(worst < 60)
        #expect(abs(panel.stage.glass!.frame.height - panel.stage.glassBox(panel.stage.shape!).height) < 0.5)
    }
    @Test func oneThatFadedAwayComesBackWithoutAJump() throws {
        let panel = try panel("fade")
        defer { SeenPanel.rest() }
        panel.show()
        let was = panel.stage.shape!
        panel.layers.forEach { $0.removeAllAnimations() }
        panel.stage.leave {}
        panel.show(250, 120)
        let first = try paths(panel.stage.body)[0].boundingBox, before = was.outline(on: panel.stage.side).boundingBox
        #expect(abs(first.width - before.width) < 0.01 && abs(first.height - before.height) < 0.01)
    }
    @Test func theSettingKnowsEveryStyle() throws {
        #expect(Project.ready)
        let setting = try #require(SettingsList.of("panel").first { $0.key == "style" })
        #expect(Set(setting.options) == Set([PanelStyle.usual] + styles) && setting.fallback as? String == PanelStyle.usual)
        #expect(setting.problem("smooth") == nil && setting.problem("wobble") != nil)
    }
}

/// The small panel in the settings window.
@MainActor @Suite(.serialized) struct PreviewOfTheMovement {
    @Test(arguments: ["lively"] + PanelStyle.all.keys.sorted()) func opensOnceInTheChosenStyleAndSaysNothingToTheWindow(_ name: String) throws {
        #expect(Project.ready)
        SeenPanel.rest()
        if Skin.config == nil { Skin.use(Config(user: [:], dir: URL(fileURLWithPath: "/tmp"))) }
        let config = Config(user: ["panel": ["style": name] as Kalon.Table], dir: URL(fileURLWithPath: "/tmp"))
        let preview = MovementStage(frame: CGRect(origin: .zero, size: MovementStage.size))
        preview.play(0, config)
        #expect(preview.panel == nil)  // nothing moves before a click
        preview.play(1, config)
        let panel = try #require(preview.panel)
        let move = panel.body.animation(forKey: "path")
        switch name {
        case "lively": #expect(move is CABasicAnimation && move?.duration == 0.5)
        case "fade": #expect(move == nil && panel.layer?.animation(forKey: "blend") != nil)
        default: #expect(move is CAKeyframeAnimation)
        }
        // A panel of its own size, grown out of the little bar, and the window's own movement is left as it was.
        #expect(panel.shape.map { $0.hollow > 0 && $0.depth < 150 } == true && Motion.style == "lively" && Motion.pace == 1)
        preview.play(2, config)
        #expect(preview.panel !== panel && panel.superview == nil)
    }
}
