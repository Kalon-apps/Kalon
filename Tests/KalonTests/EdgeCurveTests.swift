import AppKit
import Testing

@testable import Kalon

/// The shape of the hollow corners, as numbers.
@MainActor @Suite struct EdgeCurveShape {
    private let home = Home()
    private let screen = CGRect(x: 100, y: 50, width: 1000, height: 600)

    private func config(_ more: String = "", edge: String = "top") throws -> Config {
        try home.config("[bar]\ncurve_into_edge = true\nposition = \"\(edge)\"\n" + more)
    }
    /// A bar 32 thick at this edge, `ends` away from the corners of the screen.
    private func bar(_ edge: String, ends: CGFloat = 0) -> CGRect {
        BarPlaces([.init(edge: edge, thickness: 32, margin: 0, ends: ends, hides: false)], on: screen, notch: 0).frames[0]!
    }
    /// A point of the screen, `u` along the bar from its low end and `v` away from the screen edge.
    private func spot(_ edge: String, _ bar: CGRect, _ u: CGFloat, _ v: CGFloat) -> CGPoint {
        switch edge {
        case "bottom": CGPoint(x: bar.minX + u, y: screen.minY + v)
        case "left": CGPoint(x: screen.minX + v, y: bar.minY + u)
        case "right": CGPoint(x: screen.maxX - v, y: bar.minY + u)
        default: CGPoint(x: bar.minX + u, y: screen.maxY - v)
        }
    }
    private func holds(_ curve: EdgeCurve, _ path: CGPath, _ point: CGPoint) -> Bool {
        path.contains(CGPoint(x: point.x - curve.frame.minX, y: point.y - curve.frame.minY))
    }

    @Test(arguments: BarPlaces.edges) func overTheWholeEdgeTheInnerCornersAreHollow(_ edge: String) throws {
        let bar = bar(edge)
        let curve = try #require(EdgeCurve(config("radius = 20\n", edge: edge), bar: bar, screen: screen))
        let long = max(bar.width, bar.height)
        #expect(curve.size == 20 && curve.mask(flipped: false) == [] && curve.pieces.count == 2)
        #expect(curve.frame == bar.union(spot(edge, bar, 0, 52).rect).union(spot(edge, bar, long, 52).rect))
        for u: (CGFloat) -> CGFloat in [{ $0 }, { long - $0 }] {
            #expect(holds(curve, curve.fill, spot(edge, bar, u(1), 34)), "in the corner, just past the bar")
            #expect(holds(curve, curve.fill, spot(edge, bar, u(0.3), 45)), "down along the side of the screen")
            #expect(!holds(curve, curve.fill, spot(edge, bar, u(10), 42)), "inside the quarter circle")
            #expect(!holds(curve, curve.fill, spot(edge, bar, u(19), 36)), "where it ends on the bar")
            #expect(!holds(curve, curve.fill, spot(edge, bar, u(10), 16)), "the bar itself is not painted twice")
        }
        #expect(!holds(curve, curve.fill, spot(edge, bar, long / 2, 33)))
        #expect(curve.pieces.allSatisfy { screen.contains($0) && $0.width == 20 && $0.height == 20 && !$0.intersects(bar.insetBy(dx: 0.1, dy: 0.1)) })
    }
    @Test(arguments: BarPlaces.edges) func aShorterBarFlaresAtTheScreenEdge(_ edge: String) throws {
        let bar = bar(edge, ends: 100)
        let curve = try #require(EdgeCurve(config("radius = 10\nmargin_ends = 100\n", edge: edge), bar: bar, screen: screen))
        let long = max(bar.width, bar.height)
        #expect(curve.size == 10 && curve.rounded == 10 && curve.pieces.count == 2)
        for u: (CGFloat) -> CGFloat in [{ $0 }, { long - $0 }] {
            #expect(holds(curve, curve.fill, spot(edge, bar, u(-1), 1)), "beside the bar at the screen edge")
            #expect(!holds(curve, curve.fill, spot(edge, bar, u(-7), 7)), "inside the quarter circle")
            #expect(!holds(curve, curve.fill, spot(edge, bar, u(-1), 20)))
            #expect(!holds(curve, curve.fill, spot(edge, bar, u(1), 1)), "the bar itself is not painted twice")
            #expect(!holds(curve, curve.whole, spot(edge, bar, u(1), 31)), "the inner corner is round")
            #expect(holds(curve, curve.whole, spot(edge, bar, u(1), 1)), "the corner at the screen edge is filled")
        }
    }
    /// The inner corners of a shorter bar are round in the outline, those at the screen edge are not.
    @Test(arguments: BarPlaces.edges) func onlyTheInnerCornersOfAShorterBarAreRounded(_ edge: String) throws {
        let bar = bar(edge, ends: 100)
        let curve = try #require(EdgeCurve(config("radius = 10\nmargin_ends = 100\n", edge: edge), bar: bar, screen: screen))
        let long = max(bar.width, bar.height)
        for u in [1, long - 1] {
            #expect(!holds(curve, curve.whole, spot(edge, bar, u, 31)))
            #expect(holds(curve, curve.whole, spot(edge, bar, u, 1)))
        }
    }
    @Test func theSettingOfTheCornersStillCounts() throws {
        let bar = bar("top", ends: 100)
        let curve = try #require(EdgeCurve(config("radius = 10\nmargin_ends = 100\ncorners = \"left\"\n"), bar: bar, screen: screen))
        #expect(!holds(curve, curve.whole, spot("top", bar, 1, 31)) && holds(curve, curve.whole, spot("top", bar, bar.width - 1, 31)))
        #expect(curve.mask(flipped: false) == .layerMinXMinYCorner)
    }
    @Test func theLimits() throws {
        func curve(_ more: String, ends: CGFloat = 0) throws -> EdgeCurve {
            try #require(EdgeCurve(config(more + "margin_ends = \(Int(ends))\n"), bar: bar("top", ends: ends), screen: screen))
        }
        #expect(try curve("").size == 12, "without rounded corners it has a size of its own")
        #expect(try curve("radius = 30\n").size == 30, "hanging below the bar it may be larger than half the bar")
        let short = try curve("radius = 30\n", ends: 100)
        #expect(short.size == 16 && short.rounded == 16, "half the thickness")
        #expect(try curve("radius = 30\n", ends: 5).size == 5, "the room beside the bar")
        #expect(try curve("radius = 30\n", ends: 5).rounded == 16)
    }
    @Test func aFloatingBarAndASwitchThatIsOffHaveNone() throws {
        #expect(try EdgeCurve(config("margin = 4\n"), bar: bar("top"), screen: screen) == nil)
        #expect(EdgeCurve(try home.config("[bar]\nradius = 10\n"), bar: bar("top"), screen: screen) == nil)
    }
    /// Where bars meet, the one whose curve would lie on the other has none there, and the other one's frames the corner.
    @Test func aCurveNeverLiesOnAnotherBar() throws {
        let top = bar("top")
        let side = CGRect(x: screen.minX, y: screen.minY, width: 36, height: top.minY - screen.minY)
        let above = try #require(EdgeCurve(config(), bar: top, screen: screen, beside: [side]))
        #expect(above.pieces.count == 1 && above.pieces[0].maxX == screen.maxX)
        let beside = try #require(EdgeCurve(config(edge: "left"), bar: side, screen: screen, beside: [top]))
        #expect(beside.pieces.contains(CGRect(x: side.maxX, y: top.minY - 12, width: 12, height: 12)) && beside.pieces.count == 2)
    }
    @Test(arguments: BarPlaces.edges) func theLineFollowsTheCurveAndDoesNotCrossTheJoint(_ edge: String) throws {
        let bar = bar(edge)
        let curve = try #require(EdgeCurve(config("radius = 20\n", edge: edge), bar: bar, screen: screen))
        let line = curve.line(2)
        let long = max(bar.width, bar.height)
        #expect(holds(curve, line, spot(edge, bar, long / 2, 31)), "along the inner side")
        // On the circle around (20, 52), a point just outside it.
        #expect(holds(curve, line, spot(edge, bar, 20 - 21 * 0.7071, 52 - 21 * 0.7071)))
        #expect(!holds(curve, line, spot(edge, bar, 10, 31.2)), "no line where the curve joins the bar")
        #expect(!holds(curve, line, spot(edge, bar, long - 10, 31.2)))
        #expect(!holds(curve, line, spot(edge, bar, long / 2, 33)), "inside the outline")
    }
    @Test func panelsKeepClearOfTheCurve() throws {
        let config = try config()
        #expect(PanelLook(config, Theme(config: config)).barRadius == 12)
        let off = try home.config("[bar]\n")
        #expect(PanelLook(off, Theme(config: off)).barRadius == 0)
        let floating = try self.config("margin = 4\n")
        #expect(PanelLook(floating, Theme(config: floating)).barRadius == 0)
    }
    /// A panel that grows out of the bar, asked for at either end of it.
    @Test(arguments: BarPlaces.edges) func aPanelAtTheEndStaysClearOfTheCurve(_ edge: String) throws {
        let config = try config("[panel]\nattached = true\nradius = 12\n", edge: edge)
        let look = PanelLook(config, Theme(config: config))
        let bar = bar(edge)
        let upright = edge == "left" || edge == "right"
        var canvas = screen
        switch edge {
        case "bottom": (canvas.origin.y, canvas.size.height) = (screen.minY + 32, screen.height - 32)
        case "left": (canvas.origin.x, canvas.size.width) = (screen.minX + 32, screen.width - 32)
        case "right": canvas.size.width -= 32
        default: canvas.size.height -= 32
        }
        let side = PanelShape.Side(edge: edge, canvas: canvas.size)
        let long = max(bar.width, bar.height)
        for spot: CGFloat in [0, long - 20] {
            let anchor = CGRect(x: upright ? bar.minX : bar.minX + spot, y: upright ? bar.minY + spot : bar.minY, width: 20, height: 20)
            let shape = look.shape(CGSize(width: 200, height: 200), anchor: anchor, bar: bar, canvas: canvas, side: side)
            #expect(shape.hollow > 0 && shape.start - shape.hollow >= 12 && shape.end + shape.hollow <= long - 12)
        }
    }
    @Test func theSettingsSayWhenItDoesNothing() throws {
        let home = Home("[bar]\nmargin = 4\n")
        let model = SettingsModel(file: home.file)
        let setting = try #require(SettingsList.of("bar").first { $0.key == "curve_into_edge" })
        #expect(model.waits(setting, .bar) == "Counts while “Distance from the edge” is 0.")
        home.write("[bar]\n")
        #expect(SettingsModel(file: home.file).waits(setting, .bar) == nil)
    }
}

extension CGPoint { fileprivate var rect: CGRect { CGRect(origin: self, size: .zero) } }

/// Real bars in real windows that nobody sees.
@MainActor @Suite(.serialized) struct BarsThatCurve {
    private let home = Home(), screen: NSScreen
    init() throws {
        Rehearsal.unseen = true
        screen = try #require(NSScreen.screens.first)
    }
    private func bars(_ text: String, after old: [Bar] = []) throws -> [Bar] {
        let config = try home.config(text)
        var old = old
        let new = Bar.all(config, Theme(config: config), problem: nil, on: [screen], after: &old)
        old.forEach { $0.remove() }
        return new
    }
    private func curves(_ bar: Bar) -> [NSWindow] { bar.panel.childWindows ?? [] }
    private func layers(_ view: NSView) -> Int { 1 + view.subviews.map(layers).reduce(0, +) }
    private static let plain = "[bar]\nleft = [\"clock\"]\ncenter = []\nright = [\"battery\"]\n"
    private static let curved = plain + "curve_into_edge = true\nborder = \"primary\"\n"

    @Test func nothingElseMovesAndOffAddsNothing() throws {
        func shape(_ text: String) throws -> (CGRect, [CGRect], Int, Int) {
            let all = try bars(text)
            defer { all.forEach { $0.remove() } }
            return (all[0].panel.frame, all[0].widgets.map { $0.convert($0.bounds, to: all[0]) }, curves(all[0]).count, layers(all[0]))
        }
        let off = try shape(Self.plain + "border = \"primary\"\n")
        let on = try shape(Self.curved)
        #expect(off.0 == on.0 && off.1 == on.1)
        #expect(off.2 == 0 && on.2 == 1 && off.3 == on.3)
        #expect(try shape(Self.curved + "margin = 4\n").2 == 0, "a floating bar")
    }
    @Test func theBarLeavesItsLineToTheCurve() throws {
        func widths(_ text: String) throws -> [CGFloat] {
            let all = try bars(text)
            defer { all.forEach { $0.remove() } }
            return all[0].subviews.compactMap { $0.layer?.borderWidth }.filter { $0 > 0 }
        }
        #expect(try widths(Self.plain + "border = \"primary\"\n") == [1])
        #expect(try widths(Self.curved) == [])
    }
    /// Where the round corners of the background really are in the window: only on the side away from the screen edge.
    @Test(arguments: BarPlaces.edges) func aShorterBarRoundsOnlyItsInnerCorners(_ edge: String) throws {
        let all = try bars(Self.plain + "curve_into_edge = true\nposition = \"\(edge)\"\nradius = 10\nmargin_ends = 100\nblur = true\n")
        defer { all.forEach { $0.remove() } }
        let backs = all[0].subviews.filter { ($0.layer?.cornerRadius ?? 0) > 0 }
        #expect(backs.count == 2, "the colour and the glass")
        for view in backs {
            var rounded: [CGPoint] = []
            for (bit, x, y): (CACornerMask, CGFloat, CGFloat) in [
                (.layerMinXMinYCorner, 0, 0), (.layerMaxXMinYCorner, 1, 0), (.layerMinXMaxYCorner, 0, 1), (.layerMaxXMaxYCorner, 1, 1),
            ] where view.layer!.maskedCorners.contains(bit) {
                rounded.append(view.convert(CGPoint(x: x * view.bounds.width, y: y * view.bounds.height), to: nil))
            }
            let size = all[0].panel.frame.size
            let inner = rounded.filter {
                switch edge {
                case "bottom": $0.y == size.height
                case "left": $0.x == size.width
                case "right": $0.x == 0
                default: $0.y == 0
                }
            }
            #expect(rounded.count == 2 && inner.count == 2, "\(rounded)")
        }
    }
    @Test func theCurveIsOnlyDecoration() throws {
        let all = try bars(Self.curved + "opacity = 0.8\n")
        defer { all.forEach { $0.remove() } }
        let curve = try #require(curves(all[0]).first)
        #expect(curve.ignoresMouseEvents && !curve.canBecomeKey && !curve.hasShadow && curve.alphaValue == all[0].panel.alphaValue)
        #expect(curve.frame.height == all[0].panel.frame.height + 12 && curve.frame.maxY == all[0].panel.frame.maxY)
    }
    @Test func nothingOfItShowsWhileTheBarIsHidden() throws {
        let all = try bars(Self.curved + "auto_hide = true\n")
        defer { all.forEach { $0.remove() } }
        #expect(curves(all[0]).map(\.alphaValue) == [0])
        #expect(all[0].panel.frame.minY == screen.frame.maxY - 2, "the strip for the pointer")
    }
    /// Hiding slides the bar with this same call, a step at a time.
    @Test func itSlidesWithTheBar() async throws {
        let all = try bars(Self.curved + "auto_hide = true\nfullscreen = true\n")
        defer { all.forEach { $0.remove() } }
        let bar = all[0].panel
        let curve = try #require(curves(all[0]).first)
        #expect(curve.collectionBehavior == bar.collectionBehavior, "over full screen apps like the bar")
        func apart() -> CGSize { CGSize(width: curve.frame.minX - bar.frame.minX, height: curve.frame.maxY - bar.frame.maxY) }
        let before = apart()
        func slide() {
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.1
                bar.animator().setFrame(all[0].home, display: true)
            }
        }
        slide()
        #expect(await wait { bar.frame == all[0].home })
        #expect(apart() == before)
    }
    @Test func itGoesAndComesWithTheBar() throws {
        let all = try bars(Self.curved)
        defer { all.forEach { $0.remove() } }
        let curve = try #require(curves(all[0]).first)
        all[0].panel.orderOut(nil)
        #expect(!curve.isVisible)
        all[0].panel.orderFrontRegardless()
        #expect(curve.isVisible && curves(all[0]) == [curve])
    }
    @Test func aChangeLeavesOneCurveOrNone() throws {
        let first = try bars(Self.curved)
        let again = try bars(Self.curved.replacingOccurrences(of: "battery", with: "wifi"), after: first)
        #expect(again[0].panel === first[0].panel && curves(again[0]).count == 1)
        let off = try bars(Self.plain, after: again)
        defer { off.forEach { $0.remove() } }
        #expect(curves(off[0]).isEmpty)
    }
}
