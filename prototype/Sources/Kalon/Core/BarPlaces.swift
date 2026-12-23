import Foundation

/// Where the bars of one screen stand, and how much of each edge they take. Only numbers in and out, no windows.
///
/// Bars at the top and the bottom take the whole width. Those at the sides begin where these end, and below the strip beside the notch.
/// Of two at the same edge the first is the outer one. One that hides by itself takes nothing: it comes out over the free part of the
/// screen, beside the bars that stand.
struct BarPlaces {
    static let edges = ["top", "bottom", "left", "right"]
    struct Wish {
        var edge: String, thickness: CGFloat, margin: CGFloat, ends: CGFloat, hides: Bool
        var isUpright: Bool { ["left", "right"].contains(edge) }
    }
    /// In the order of the wishes. nil for a bar there is no room for.
    private(set) var frames: [CGRect?]
    /// By the bars that stand, their distance from the edge included.
    private(set) var taken: [String: CGFloat] = ["top": 0, "bottom": 0, "left": 0, "right": 0]
    private let screen: CGRect, wishes: [Wish]
    private static let least: CGFloat = 10

    init(_ wishes: [Wish], on screen: CGRect, notch: CGFloat) {
        self.wishes = wishes
        self.screen = screen
        frames = wishes.map { _ in nil }
        /// What no bar has taken yet, as a bar at this edge sees it.
        func free(_ edge: String, _ taken: [String: CGFloat]) -> CGRect {
            let upright = ["left", "right"].contains(edge)
            let top = upright ? max(notch, taken["top"]!) : taken["top"]!
            let (left, right) = (taken["left"]!, taken["right"]!)
            return CGRect(
                x: screen.minX + left, y: screen.minY + taken["bottom"]!, width: max(0, screen.width - left - right),
                height: max(0, screen.height - top - taken["bottom"]!))
        }
        for upright in [false, true] {
            for (index, wish) in wishes.enumerated() where wish.isUpright == upright && !wish.hides {
                frames[index] = Self.place(wish, in: free(wish.edge, taken))
                if let frame = frames[index] { taken[wish.edge] = Self.reach(frame, wish.edge, screen) }
            }
        }
        let standing = frames.compactMap { $0 }
        var hiding = taken  // those that hide stand beside each other too, once they are out
        for (index, wish) in wishes.enumerated() where wish.hides {
            var around = taken
            around[wish.edge] = hiding[wish.edge]
            let short = Self.place(wish, in: free(wish.edge, around))
            if !wish.isUpright { (around["left"], around["right"]) = (0, 0) }
            let whole = Self.place(wish, in: free(wish.edge, around))
            frames[index] = standing.contains { whole?.intersects($0) == true } ? short : whole
            if let frame = frames[index] { hiding[wish.edge] = Self.reach(frame, wish.edge, screen) }
        }
    }
    /// The bar at its edge of what is free. A screen that is too small makes it smaller.
    private static func place(_ wish: Wish, in free: CGRect) -> CGRect? {
        let (long, deep) = wish.isUpright ? (free.height, free.width) : (free.width, free.height)
        guard long >= least, deep >= least else { return nil }
        let thick = min(wish.thickness, deep)
        let away = min(wish.margin, deep - thick)
        let ends = max(0, min(wish.ends, (long - thick) / 2))
        switch wish.edge {
        case "bottom": return CGRect(x: free.minX + ends, y: free.minY + away, width: long - 2 * ends, height: thick)
        case "left": return CGRect(x: free.minX + away, y: free.minY + ends, width: thick, height: long - 2 * ends)
        case "right": return CGRect(x: free.maxX - away - thick, y: free.minY + ends, width: thick, height: long - 2 * ends)
        default: return CGRect(x: free.minX + ends, y: free.maxY - away - thick, width: long - 2 * ends, height: thick)
        }
    }
    /// How far something reaches into the screen from an edge.
    static func reach(_ frame: CGRect, _ edge: String, _ screen: CGRect) -> CGFloat {
        switch edge {
        case "bottom": frame.maxY - screen.minY
        case "left": frame.maxX - screen.minX
        case "right": screen.maxX - frame.minX
        default: screen.maxY - frame.minY
        }
    }
    func place(_ index: Int) -> (home: CGRect, away: CGRect)? { frames[index].map { ($0, away(index)) } }
    /// Where a bar that hides waits: past the edge of the screen, also when others stand there, because those may be see-through or shorter.
    /// Two points stay and notice the pointer. Where another bar lies over them, that one notices it and calls this one.
    func away(_ index: Int) -> CGRect {
        guard let home = frames[index] else { return .zero }
        let edge = wishes[index].edge
        let back = Self.reach(home, edge, screen) - 2
        switch edge {
        case "bottom": return home.offsetBy(dx: 0, dy: -back)
        case "left": return home.offsetBy(dx: -back, dy: 0)
        case "right": return home.offsetBy(dx: back, dy: 0)
        default: return home.offsetBy(dx: 0, dy: back)
        }
    }
}

extension BarPlaces.Wish {
    init(_ bar: Config) {
        edge = bar.str("bar", "position")
        hides = bar.flag("bar", "auto_hide")
        margin = bar.num("bar", "margin")
        ends = bar.num("bar", "margin_ends")
        thickness = max(10, bar.num("bar", "thickness"))
        if isUpright { thickness += 6 }
    }
}

/// A bar as everything else sees it that must keep clear of it.
struct Standing: Codable, Equatable {
    let frame: CGRect, edge: String
    /// The part of the screen that neither the bars nor the notch need.
    static func free(_ screen: CGRect, notch: CGFloat, _ bars: [Standing]) -> CGRect {
        var taken: [String: CGFloat] = ["top": notch]
        for bar in bars where !bar.frame.isEmpty && screen.intersects(bar.frame) { taken[bar.edge] = max(taken[bar.edge] ?? 0, BarPlaces.reach(bar.frame, bar.edge, screen)) }
        func at(_ edge: String) -> CGFloat { taken[edge] ?? 0 }
        return CGRect(
            x: screen.minX + at("left"), y: screen.minY + at("bottom"), width: max(0, screen.width - at("left") - at("right")),
            height: max(0, screen.height - at("top") - at("bottom")))
    }
}
