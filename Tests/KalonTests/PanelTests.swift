import AppKit
import Testing

@testable import Kalon

@MainActor @Suite struct GrowingOutOfTheBar {
    init() { #expect(Project.ready) }
    private let canvas = CGRect(x: 0, y: 0, width: 1500, height: 900)
    private func look(_ text: String = "") throws -> PanelLook {
        let config = Config(user: try Toml.parse(text), dir: URL(fileURLWithPath: "/tmp"))
        return PanelLook(config, Theme(config: config))
    }
    private func pieces(_ path: CGPath) -> [CGPathElementType] {
        var all: [CGPathElementType] = []
        path.applyWithBlock { all.append($0.pointee.type) }
        return all
    }
    @Test func aPanelJoinsTheBarAndStaysInsideIt() throws {
        let bar = CGRect(x: 0, y: 900, width: 1500, height: 40)
        let look = try look("[bar]\nborder = \"primary\"\nborder_width = 2")
        #expect(look.attached)
        for (edge, bar) in [
            ("top", bar), ("bottom", bar), ("left", CGRect(x: -40, y: 0, width: 40, height: 900)), ("right", CGRect(x: 1500, y: 0, width: 40, height: 900)),
        ] {
            let side = PanelShape.Side(edge: edge, canvas: canvas.size)
            for x in [0.0, 700, 1500] {
                let anchor = side.vertical ? CGRect(x: bar.minX, y: min(x, 880), width: 40, height: 20) : CGRect(x: x, y: bar.minY, width: 20, height: 40)
                let shape = look.shape(CGSize(width: 320, height: 400), anchor: anchor, bar: bar, canvas: canvas, side: side)
                let outline = shape.outline(on: side)
                #expect(canvas.insetBy(dx: -0.01, dy: -0.01).contains(outline.boundingBox))
                // It covers the bar's own line, and its box has the size of the content.
                let near = side.point(shape.start - 1, 0.5)
                #expect(outline.contains(near) && shape.box(on: side).size == CGSize(width: 320, height: 400))
                #expect(pieces(outline) == pieces(shape.folded.outline(on: side)))
                #expect(pieces(shape.rim(on: side, width: 2)) == pieces(shape.folded.rim(on: side, width: 2)))
                let folded = shape.folded.outline(on: side).boundingBox
                #expect(min(folded.width, folded.height) <= 2.01)  // nothing but the line of the bar
            }
        }
    }
    @Test func withoutABarToGrowFromItFloats() throws {
        #expect(try !look("[panel]\nattached = false").attached)
        #expect(try !look("[bar]\nbackground = \"none\"").attached)
        #expect(try !look("[bar]\nbackground_opacity = 0.2").attached)
        let side = PanelShape.Side(edge: "top", canvas: canvas.size)
        let anchor = CGRect(x: 700, y: 900, width: 20, height: 40)
        let shape = try look("[panel]\nattached = false").shape(CGSize(width: 300, height: 200), anchor: anchor, bar: anchor, canvas: canvas, side: side)
        #expect(shape.hollow == 0 && shape.box(on: side).maxY < canvas.maxY - 7)
        // The notch is shorter than a panel, so that floats as well.
        let notch = try look().shape(CGSize(width: 300, height: 200), anchor: anchor, bar: anchor, canvas: canvas, side: side)
        #expect(notch.hollow == 0)
    }
    @Test func theSpeedIsThePersonsOwn() throws {
        Motion.use(Config(user: try Toml.parse("[panel]\nanimation = 0"), dir: URL(fileURLWithPath: "/tmp")))
        #expect(Motion.still)
        Motion.use(Config(user: [:], dir: URL(fileURLWithPath: "/tmp")))
        #expect(Motion.place.seconds == 0.5)
    }
}

/// macOS says that a pointer at the very top of the screen is at the first height above it.
@Suite struct TheTopEdgeOfTheScreen {
    private let bar = NSRect(x: 0, y: 1085, width: 1728, height: 32)
    @Test func aClickThereIsInTheBar() {
        #expect(bar.holds(pointer: NSPoint(x: 900, y: 1117)) && bar.holds(pointer: NSPoint(x: 0, y: 1100)))
        #expect(!bar.holds(pointer: NSPoint(x: 900, y: 1085)) && !bar.holds(pointer: NSPoint(x: 1728, y: 1100)) && !bar.holds(pointer: NSPoint(x: 900, y: 1000)))
    }
}
