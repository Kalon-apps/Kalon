import AppKit

struct Look { let config: Config, theme: Theme, vertical: Bool, thickness: CGFloat }

/// Base for everything in the bar: size along the bar, hover, clicks, scrolling.
class Widget: NSView {
    let name: String, type: String, look: Look
    private let hoverLayer = CALayer()
    private var scrolled: CGFloat = 0, hoverTimer: Timer?
    var limit: CGFloat?
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }
    var topic: Topic { Topic(rawValue: type) ?? .script }
    var length: CGFloat { 0 }
    var flexible: Bool { false }
    var hovers: Bool { true }
    func refresh() {}
    var allowed: Bool { look.config.own(name, "enabled") as? Bool ?? true }
    private(set) var pointed = false
    /// Called when the pointer arrives or leaves, for widgets that open up.
    func pointedChanged() {}

    init(_ name: String, _ look: Look) {
        self.name = name; self.look = look; type = look.config.type(name)
        super.init(frame: .zero)
        wantsLayer = true; layerContentsRedrawPolicy = .duringViewResize; clipsToBounds = true
        layer?.addSublayer(hoverLayer); hoverLayer.zPosition = -1
        rest = look.theme.color(look.config.sstr(name, "background"), look.config.snum(name, "background_opacity") * (look.config.groupOf[name] == nil ? look.config.through : 1)).cgColor; hoverLayer.maskedCorners = Theme.corners(look.config.sstr(name, "corners"), flipped: true); hoverLayer.backgroundColor = rest; hoverLayer.cornerRadius = min(look.config.snum(name, "radius"), height / 2)
        let edge = color("border"); if edge.alphaComponent > 0 { hoverLayer.borderColor = edge.cgColor; hoverLayer.borderWidth = look.config.snum(name, "border_width") }
        alphaValue = look.config.snum(name, "opacity")
    }
    required init?(coder: NSCoder) { nil }
    private var rest: CGColor = .clear

    /// How tall this widget's box is (how wide, on a vertical bar).
    var height: CGFloat { number(look.config.style(name, "height")) ?? look.thickness - look.config.snum(name, "inset") * 2 }
    /// Moves the content up or down inside the bar, to line up fonts that sit high or low.
    var offset: CGFloat { look.config.snum(name, "offset") }
    func edge(_ k: String, _ side: String) -> CGFloat { Config.edge({ look.config.style(name, $0) }, k, side) }
    func color(_ k: String, _ state: String? = nil) -> NSColor { look.theme.color(look.config.sstr(name, k, state)) }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let cut = ((look.vertical ? bounds.width : bounds.height) - height) / 2
        hoverLayer.frame = look.vertical ? bounds.insetBy(dx: cut, dy: 0) : bounds.insetBy(dx: 0, dy: cut)
        CATransaction.commit()
    }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas()
    }
    func action(_ k: String) -> String? { look.config.own(name, k) as? String ?? Actions.defaults[type]?[k] }
    override func mouseEntered(with e: NSEvent) {
        pointed = true; pointedChanged()
        if hovers { hoverLayer.backgroundColor = color("hover_background").cgColor }
        if let a = action("on_hover") { hoverTimer = .scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in self?.fire(a) } }
    }
    override func mouseExited(with e: NSEvent) { pointed = false; pointedChanged(); hoverLayer.backgroundColor = rest; hoverTimer?.invalidate() }
    func fire(_ a: String) { Actions.perform(a, from: self, widget: name) }
    override func mouseDown(with e: NSEvent) { if hovers { hoverLayer.backgroundColor = color("hover_background").withAlphaComponent(color("hover_background").alphaComponent * 1.9).cgColor } }
    override func mouseUp(with e: NSEvent) { if hovers { hoverLayer.backgroundColor = color("hover_background").cgColor }; if let a = action("click") { fire(a) } }
    override func rightMouseDown(with e: NSEvent) { if let a = action("right_click") { fire(a) } else { super.rightMouseDown(with: e) } }
    override func otherMouseUp(with e: NSEvent) { if let a = action("middle_click") { fire(a) } }
    override func scrollWheel(with e: NSEvent) {
        guard e.momentumPhase == [] else { return }
        if e.phase == .began { scrolled = 0 }
        scrolled += e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 12)
        let step: CGFloat = type == "workspaces" ? 30 : 10
        while abs(scrolled) >= step {
            if let a = action(scrolled > 0 ? "scroll_up" : "scroll_down") { fire(a) }
            scrolled -= scrolled > 0 ? step : -step
        }
    }
}
