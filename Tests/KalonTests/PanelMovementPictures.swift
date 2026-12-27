import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// What one moment of a panel looks like, read from the animations that were handed to Core Animation.
private struct Moment {
    /// The outline, and the content's offset, size and clearness, and the clearness of it all.
    var outline: CGPath, offset = CGPoint.zero, size = 1.0, content = 1.0, all = 1.0
}

/// One movement as the stage set it up, to be asked about any moment after it started.
@MainActor private struct Recording {
    private let path: CAAnimation?, rest: CGPath, slide: CAAnimation?, grow: CAAnimation?, blend: CAAnimation?, all: CAAnimation?
    var shifted = CGPoint.zero
    init(_ panel: SeenPanel) {
        let stage = panel.stage
        func copy(_ layer: CALayer?, _ key: String) -> CAAnimation? { layer?.animation(forKey: key) }
        path = copy(stage.body, "path")
        rest = stage.body.path!
        slide = copy(stage.host?.layer, "slide")
        grow = copy(stage.host?.layer, "grow")
        blend = copy(stage.host?.layer, "blend")
        all = copy(stage.layer, "blend")
    }
    var seconds: Double { [path, slide, grow, blend, all].compactMap { $0?.duration }.max() ?? 0 }
    /// Where an animation is between two of its values.
    private func between(_ move: CAAnimation, _ time: Double) -> (Any, Any, Double) {
        let done = max(0, min(1, move.duration > 0 ? time / move.duration : 1))
        if let frames = move as? CAKeyframeAnimation {
            let values = frames.values!, place = done * Double(values.count - 1), before = min(Int(place), values.count - 2)
            return (values[before], values[before + 1], place - Double(before))
        }
        let basic = move as! CABasicAnimation
        return (basic.fromValue!, basic.toValue!, Self.curve(move.timingFunction!, done))
    }
    static func curve(_ timing: CAMediaTimingFunction, _ x: Double) -> Double {
        var a: [Float] = [0, 0], b: [Float] = [0, 0]
        timing.getControlPoint(at: 1, values: &a)
        timing.getControlPoint(at: 2, values: &b)
        func at(_ t: Double, _ p: Float, _ q: Float) -> Double {
            let u = 1 - t
            return 3 * u * u * t * Double(p) + 3 * u * t * t * Double(q) + t * t * t
        }
        var low = 0.0, high = 1.0
        for _ in 0..<40 {
            let t = (low + high) / 2
            if at(t, a[0], b[0]) < x { low = t } else { high = t }
        }
        return at(low, a[1], b[1])
    }
    private static func points(_ path: CGPath) -> [(CGPathElementType, [CGPoint])] {
        var all: [(CGPathElementType, [CGPoint])] = []
        path.applyWithBlock {
            let element = $0.pointee, count = [CGPathElementType.moveToPoint: 1, .addLineToPoint: 1, .addQuadCurveToPoint: 2, .addCurveToPoint: 3][element.type] ?? 0
            all.append((element.type, (0..<count).map { element.points[$0] }))
        }
        return all
    }
    private static func mix(_ a: CGPath, _ b: CGPath, _ part: Double) -> CGPath {
        let path = CGMutablePath()
        for (one, two) in zip(points(a), points(b)) {
            let p = zip(one.1, two.1).map { CGPoint(x: $0.x + ($1.x - $0.x) * part, y: $0.y + ($1.y - $0.y) * part) }
            switch one.0 {
            case .moveToPoint: path.move(to: p[0])
            case .addLineToPoint: path.addLine(to: p[0])
            case .addCurveToPoint: path.addCurve(to: p[2], control1: p[0], control2: p[1])
            default: path.closeSubpath()
            }
        }
        return path
    }
    private func number(_ move: CAAnimation?, _ time: Double, _ otherwise: Double) -> Double {
        guard let move else { return otherwise }
        let (a, b, part) = between(move, time)
        let one = (a as! NSNumber).doubleValue, two = (b as! NSNumber).doubleValue
        return one + (two - one) * part
    }
    func at(_ time: Double) -> Moment {
        var outline = rest
        if let path {
            let (a, b, part) = between(path, time)
            outline = Self.mix(a as! CGPath, b as! CGPath, part)
        }
        var moment = Moment(outline: outline)
        if let slide {
            let (a, b, part) = between(slide, time)
            let one = (a as! NSValue).pointValue, two = (b as! NSValue).pointValue
            moment.offset = CGPoint(x: one.x + shifted.x + (two.x - one.x - shifted.x) * part, y: one.y + shifted.y + (two.y - one.y - shifted.y) * part)
        }
        if let grow {
            let (a, b, part) = between(grow, time)
            let one = (a as! NSValue).caTransform3DValue.m11, two = (b as! NSValue).caTransform3DValue.m11
            moment.size = one + (two - one) * part
        }
        moment.content = number(blend, time, 1)
        moment.all = number(all, time, 1)
        return moment
    }
}

/// `KALON_MOTION_PICTURES=FOLDER` saves film strips of every style there, and the numbers behind them.
@MainActor @Suite(.serialized) struct PicturesOfTheStyles {
    private static let names = ["lively"] + PanelStyle.all.keys.sorted()
    private static let canvas = SeenPanel.canvas

    /// A panel opening; one turned back while it opens; one leaving; one turning into a smaller one.
    private func story(_ style: String, _ story: String) throws -> (recordings: [(from: Double, take: Recording)], content: [CGSize], seconds: Double) {
        let panel = try SeenPanel("[panel]\nstyle = \"\(style)\"\nanimation = 0.45\n")
        var time = 100.0
        panel.stage.clock = { time }
        func settle() {
            time += 10
            panel.layers.forEach { $0.removeAllAnimations() }
        }
        let big = CGSize(width: 320, height: 300), small = CGSize(width: 250, height: 180)
        panel.show(big.width, big.height)
        var all = [(from: 0.0, take: Recording(panel))]
        var content = [big]
        switch story {
        case "leaving":
            settle()
            panel.stage.leave {}
            all = [(0, Recording(panel))]
        case "caught":
            // The usual movement goes on from what is on the screen, which a window nobody draws cannot say. So it is put there by hand.
            time += 0.1
            if style == "lively" {
                let now = all[0].take.at(0.1)
                panel.layers.forEach { $0.removeAllAnimations() }
                panel.stage.body.path = now.outline
                panel.stage.leave {}
                var take = Recording(panel)
                take.shifted = now.offset
                all.append((0.1, take))
            } else {
                panel.stage.leave {}
                all.append((0.1, Recording(panel)))
            }
        case "changing":
            settle()
            panel.show(small.width, small.height, at: 380)
            all = [(0, Recording(panel))]
            content = [small]
        default: break
        }
        SeenPanel.rest()
        let end = all.last!
        return (all, content, end.from + end.take.seconds)
    }
    private func moment(_ story: (recordings: [(from: Double, take: Recording)], content: [CGSize], seconds: Double), _ time: Double) -> Moment {
        let part = story.recordings.last { $0.from <= time }!
        return part.take.at(time - part.from)
    }

    /// Words and lines, so that a change of size or a blur would be seen.
    private func draw(_ context: CGContext, content size: CGSize, box: CGRect) {
        context.setFillColor(NSColor(white: 1, alpha: 0.1).cgColor)
        for row in 0..<Int((size.height - 60) / 44) {
            context.addPath(CGPath(roundedRect: CGRect(x: box.minX + 16, y: box.maxY - 92 - CGFloat(row) * 44, width: size.width - 32, height: 34), cornerWidth: 8, cornerHeight: 8, transform: nil))
        }
        context.fillPath()
        func write(_ text: String, _ size: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor.white])
            NSGraphicsContext.restoreGraphicsState()
        }
        write("Sound", 20, box.minX + 16, box.maxY - 40)
        for row in 0..<Int((size.height - 60) / 44) {
            write(["MacBook speakers", "Headphones", "Desk display", "AirPods", "Living room"][row % 5], 13, box.minX + 28, box.maxY - 84 - CGFloat(row) * 44)
        }
    }
    private func picture(_ story: (recordings: [(from: Double, take: Recording)], content: [CGSize], seconds: Double), _ time: Double, in context: CGContext) {
        let canvas = Self.canvas, now = moment(story, time)
        // Only the middle of the canvas, under the bar.
        context.translateBy(x: -230, y: -(canvas.maxY - 330))
        context.setFillColor(NSColor(red: 0.55, green: 0.62, blue: 0.72, alpha: 1).cgColor)
        context.fill(CGRect(x: 230, y: canvas.maxY - 330, width: 440, height: 362))
        let surface = NSColor(red: 0.12, green: 0.12, blue: 0.15, alpha: 1)
        context.setFillColor(surface.cgColor)
        context.fill(CGRect(x: 0, y: canvas.maxY, width: canvas.width, height: 32))
        context.setAlpha(now.all)
        context.addPath(now.outline)
        context.fillPath()
        context.saveGState()
        context.addPath(now.outline)
        context.clip()
        context.setAlpha(now.all * now.content)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        let size = story.content.last!
        let middle: CGFloat = size.width < 300 ? 380 : 450
        var box = CGRect(x: middle - size.width / 2, y: canvas.maxY - size.height, width: size.width, height: size.height).offsetBy(dx: now.offset.x, dy: now.offset.y)
        context.translateBy(x: box.midX, y: box.midY)
        context.scaleBy(x: now.size, y: now.size)
        context.translateBy(x: -box.midX, y: -box.midY)
        box = box.integral.offsetBy(dx: 0, dy: 0)
        draw(context, content: size, box: box)
        context.endTransparencyLayer()
        context.restoreGState()
    }
    private func strip(_ name: String, _ kind: String, _ folder: URL) throws {
        let story = try story(name, kind)
        let times = (0..<10).map { story.seconds * pow(Double($0) / 9, 1.35) }
        let wide = 440, high = 362, label = 26
        let map = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: wide * 5, pixelsHigh: (high + label) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: map)!.cgContext
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: wide * 5, height: (high + label) * 2))
        for (index, time) in times.enumerated() {
            context.saveGState()
            context.translateBy(x: CGFloat(index % 5 * wide), y: CGFloat((1 - index / 5) * (high + label)))
            context.clip(to: CGRect(x: 0, y: 0, width: wide - 4, height: high + label))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            ("\(name), \(kind): \(Int((time * 1000).rounded())) ms" as NSString).draw(
                at: CGPoint(x: 8, y: CGFloat(high) + 5), withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black])
            NSGraphicsContext.restoreGraphicsState()
            picture(story, time, in: context)
            context.restoreGState()
        }
        try map.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("\(name)-\(kind).png"))
    }

    @Test func filmStripsAndNumbers() throws {
        guard let folder = ProcessInfo.processInfo.environment["KALON_MOTION_PICTURES"].map({ URL(fileURLWithPath: $0) }) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var numbers: [String: [String: Any]] = [:]
        for name in Self.names {
            for kind in ["opening", "caught", "leaving", "changing"] {
                try strip(name, kind, folder)
                let story = try story(name, kind)
                // 240 moments in a second: how wide and deep it is and where, and the content.
                let frames = (0...Int((story.seconds * 240).rounded(.up))).map { frame -> [Double] in
                    let now = moment(story, Double(frame) / 240), box = now.outline.boundingBox
                    return [box.minX, box.width, box.height, now.offset.x, now.offset.y, now.size, now.content, now.all].map { (Double($0) * 1000).rounded() / 1000 }
                }
                numbers[name, default: [:]][kind] = frames
            }
        }
        try JSONSerialization.data(withJSONObject: numbers, options: [.sortedKeys]).write(to: folder.appendingPathComponent("moments.json"))
    }

    /// `KALON_MOTION_COST=1` says what opening costs: time in our own code, layers, animations and memory.
    @Test func whatOpeningCosts() throws {
        guard ProcessInfo.processInfo.environment["KALON_MOTION_COST"] != nil else { return }
        func footprint() -> Double {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
            return Double(info.phys_footprint) / 1_048_576
        }
        let look = "[bar]\nborder = \"primary\"\nborder_width = 2\nblur = true\n"
        for round in 0..<2 {  // the first warms everything up
            for name in Self.names {
                var shows: [Double] = [], moves: [Double] = [], layers = 0, animations = 0, held = 0.0
                for _ in 0..<40 {
                    try autoreleasepool {
                        let panel = try SeenPanel(look + "[panel]\nstyle = \"\(name)\"\nanimation = 0.45\n")
                        let start = CACurrentMediaTime()
                        panel.show()
                        shows.append((CACurrentMediaTime() - start) * 1000)
                        layers = panel.layers.count
                        animations = panel.animations.count
                        // The movement alone, on content that is there already.
                        let again = CACurrentMediaTime()
                        panel.stage.leave {}
                        moves.append((CACurrentMediaTime() - again) * 1000)
                    }
                }
                let before = footprint()
                var kept: [SeenPanel] = []
                for _ in 0..<20 {
                    let panel = try SeenPanel(look + "[panel]\nstyle = \"\(name)\"\nanimation = 0.45\n")
                    panel.show()
                    kept.append(panel)
                }
                held = (footprint() - before) / 20
                kept = []
                SeenPanel.rest()
                if round == 1 {
                    print(String(format: "cost %@ open %.3f ms leave %.3f ms layers %d animations %d memory %.2f MB", name, shows.sorted()[20], moves.sorted()[20], layers, animations, held))
                }
            }
        }
    }
}
