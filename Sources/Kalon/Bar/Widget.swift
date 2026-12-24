import AppKit

/// Base of everything in the bar: its box, hovering, clicks and scrolling. Subclasses decide how long they are and what they draw.
class Widget: NSView {
    let style: Style, kind: WidgetKind.Type
    /// The longest this widget may be right now, set by the bar when space runs out.
    var limit: CGFloat?
    /// Left out because the bar is full.
    var crowded = false
    /// The names of those that have to be seen for now.
    static var mustShow: Set<String> = []
    /// Never left out for want of room: a mistake in the settings, and what has to be seen for now.
    var stays: Bool { kind == ProblemKind.self || Self.mustShow.contains(name) }
    private(set) var pointed = false
    private let box = CALayer(), restColor: CGColor
    private var scrolled: CGFloat = 0, hoverTimer: Timer?

    var name: String { style.name }
    var length: CGFloat { 0 }
    var hovers: Bool { true }
    /// Reads its source again.
    func refresh() {}
    /// The pointer arrived or left.
    func pointedChanged() {}

    // MARK: for people who listen to the screen
    /// What VoiceOver says after the widget's name.
    var spoken: String { "" }
    /// Things inside that can be pressed one by one, such as workspaces.
    var parts: [(name: String, box: NSRect, press: () -> Void)] { [] }
    override func isAccessibilityElement() -> Bool { length > 0 && !isHidden }
    override func accessibilityRole() -> NSAccessibility.Role? { parts.isEmpty ? .button : .group }
    override func accessibilityLabel() -> String? { name.replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression).capitalized }
    override func accessibilityValue() -> Any? { spoken }
    override func accessibilityPerformPress() -> Bool {
        // One with parts is pressed part by part; a press on the whole of it must not hit whichever is in the middle.
        if parts.isEmpty { clicked(at: NSPoint(x: bounds.midX, y: bounds.midY)) } else { perform(action("click")) }
        return true
    }
    override func accessibilityPerformShowMenu() -> Bool {
        perform(rightClick)
        return true
    }
    override func accessibilityChildren() -> [Any]? {
        let new = parts
        if new.map(\.name) != spokenParts.map(\.name) { spokenParts = new.map { Part($0.name, in: self) } }
        for (part, now) in zip(spokenParts, new) { part.update(now.box, now.press) }
        return spokenParts
    }
    /// macOS asks about them later and does not keep them itself.
    private var spokenParts: [Part] = []
    private final class Part: NSAccessibilityElement {
        let name: String
        private weak var widget: Widget?
        private var press: () -> Void = {}
        init(_ name: String, in widget: Widget) {
            self.name = name
            self.widget = widget
            super.init()
            setAccessibilityRole(.button)
            setAccessibilityLabel(name)
            setAccessibilityParent(widget)
        }
        func update(_ box: NSRect, _ press: @escaping () -> Void) {
            self.press = press
            if let widget { setAccessibilityFrame(widget.window?.convertToScreen(widget.convert(box, to: nil)) ?? .zero) }
        }
        override func accessibilityPerformPress() -> Bool {
            press()
            return true
        }
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }

    init(_ style: Style, _ kind: WidgetKind.Type) {
        self.style = style
        self.kind = kind
        let config = style.config
        let grouped = config.groupOf[style.name] != nil
        restColor = style.look.theme.color(style.text("background"), style.number("background_opacity") * (grouped ? 1 : config.through)).cgColor
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        clipsToBounds = true
        layer?.addSublayer(box)
        box.zPosition = -1
        box.backgroundColor = restColor
        box.maskedCorners = Theme.corners(style.text("corners"), flipped: true)
        box.cornerRadius = min(style.number("radius"), style.height / 2)
        let edge = style.color("border")
        if edge.alphaComponent > 0 {
            box.borderColor = edge.cgColor
            box.borderWidth = style.number("border_width")
        }
        alphaValue = style.number("opacity")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let spare = ((style.vertical ? bounds.width : bounds.height) - style.height) / 2
        box.frame = style.vertical ? bounds.insetBy(dx: spare, dy: 0) : bounds.insetBy(dx: 0, dy: spare)
    }
    override func setFrameSize(_ size: NSSize) {
        let old = frame.size
        super.setFrameSize(size)
        if size != old { needsDisplay = true }
    }

    // MARK: the mouse
    func action(_ event: String) -> String? { style.option(event) ?? kind.clicks[event] }
    func perform(_ action: String?) { if let action { Actions.perform(action, from: self, widget: name) } }
    private func tint(_ strength: CGFloat) {
        guard hovers else { return }
        let color = style.color("hover_background")
        box.backgroundColor = color.withAlphaComponent(min(1, color.alphaComponent * strength)).cgColor
    }
    override func mouseEntered(with event: NSEvent) {
        pointed = true
        pointedChanged()
        tint(1)
        guard let action = action("on_hover") else { return }
        hoverTimer = .scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in self?.perform(action) }
    }
    override func mouseExited(with event: NSEvent) {
        pointed = false
        pointedChanged()
        box.backgroundColor = restColor
        hoverTimer?.invalidate()
        hoverTimer = nil
    }
    override func mouseDown(with event: NSEvent) { tint(1.9) }
    /// A press that ends somewhere else was a change of mind.
    override func mouseUp(with event: NSEvent) {
        let spot = convert(event.locationInWindow, from: nil)
        guard bounds.contains(spot) else { return }
        tint(1)
        clicked(at: spot)
    }
    func clicked(at spot: NSPoint) {
        // A script or an extension may name it for the moment, such as "stop". What the person set comes first.
        if ["script", "extension"].contains(kind.name), style.option("click") as String? == nil, let feed = FeedSource.shared.feeds[name],
            let click = feed.click
        {
            // By name only, never a command for the shell: nothing on the widget says what a click will do.
            Actions.perform(click, by: .stranger, from: self, widget: name)
        } else {
            perform(action("click"))
        }
    }
    /// The person's own, from the widget, its group or [style]. Otherwise the widget's own menu.
    var rightClick: String { style.config.style(name, "right_click") as? String ?? "panel.widget" }
    override func rightMouseDown(with _: NSEvent) { perform(rightClick) }
    override func otherMouseUp(with event: NSEvent) { perform(action("middle_click")) }
    /// How far to scroll for one step.
    var scrollStep: CGFloat { 10 }
    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        if event.phase == .began { scrolled = 0 }
        // Up is where the finger goes, also when macOS turns pages the "natural" way round.
        scrolled += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12) * (event.isDirectionInvertedFromDevice ? -1 : 1)
        while abs(scrolled) >= scrollStep {
            perform(action(scrolled > 0 ? "scroll_up" : "scroll_down"))
            scrolled -= scrolled > 0 ? scrollStep : -scrollStep
        }
    }
}
