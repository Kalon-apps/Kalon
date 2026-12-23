import AppKit

/// One bar on one screen. Lays its widgets out along whichever edge it sits on.
final class Bar: NSView, NSWindowDelegate {
    let panel: NSPanel, screen: NSScreen, look: Look, position: String
    private let lanes: (left: [WidgetGroup], center: [WidgetGroup], right: [WidgetGroup])
    var groups: [WidgetGroup] { lanes.left + lanes.center + lanes.right }
    var widgets: [Widget] { groups.flatMap(\.widgets) }
    private let home: NSRect
    private var slide: Timer?, warm: Timer?

    override var isFlipped: Bool { true }

    /// The bar that stood here before, if any, is taken away.
    init(screen: NSScreen, config: Config, theme: Theme, problem: String?, after old: Bar? = nil) {
        self.screen = screen
        position = config.str("bar", "position")
        let vertical = ["left", "right"].contains(position)
        look = Look(config: config, theme: theme, vertical: vertical, thickness: Self.thickness(config))
        home = Self.frame(on: screen, position, look)
        let look = look
        ProblemKind.problem = problem ?? ""
        func lane(_ side: String) -> [WidgetGroup] { config.groups(side).map { WidgetGroup($0.name, $0.widgets, look) } }
        let home = home
        lanes = (lane("left"), lane("center"), (problem == nil ? [] : [WidgetGroup(nil, ["error"], look)]) + lane("right"))
        // The same place and the same colours: the window stays, and only what moved is seen to move.
        let last = old?.canStay(home, theme, config) == true ? old : nil
        panel = last?.panel ?? Panel(contentRect: home, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init(frame: NSRect(origin: .zero, size: home.size))
        setUpPanel()
        addBackground()
        groups.forEach(addSubview)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        let before = last?.spots
        panel.contentView = self
        place(animated: false)
        if hidesItself { panel.setFrame(away, display: false) }
        panel.orderFrontRegardless()
        if let last, let before { goOn(from: last, before) }
        old?.remove()
    }
    required init?(coder: NSCoder) { nil }
    private func canStay(_ home: NSRect, _ theme: Theme, _ config: Config) -> Bool {
        home == self.home && theme.roles == look.theme.roles && !hidesItself && !config.flag("bar", "auto_hide")
    }

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override func constrainFrameRect(_ frame: NSRect, to: NSScreen?) -> NSRect { frame }  // macOS would push it below the menu bar
    }
    /// How much of the screen's edge the bar keeps for itself. One that hides needs none.
    static func room(_ config: Config) -> Double {
        if config.flag("bar", "auto_hide") { return 0 }
        return Double(thickness(config) + config.num("bar", "margin"))
    }
    private static func thickness(_ config: Config) -> CGFloat {
        max(10, config.num("bar", "thickness")) + (["left", "right"].contains(config.str("bar", "position")) ? 6 : 0)
    }
    private static func frame(on screen: NSScreen, _ position: String, _ look: Look) -> NSRect {
        let all = screen.frame
        let thick = look.thickness
        let away = look.config.num("bar", "margin")
        let ends = look.config.num("bar", "margin_ends")
        let long = max(thick, (look.vertical ? all.height - screen.safeAreaInsets.top : all.width) - 2 * ends)
        switch position {
        case "bottom": return NSRect(x: all.minX + ends, y: all.minY + away, width: long, height: thick)
        case "left": return NSRect(x: all.minX + away, y: all.minY + ends, width: thick, height: long)
        case "right": return NSRect(x: all.maxX - away - thick, y: all.minY + ends, width: thick, height: long)
        default: return NSRect(x: all.minX + ends, y: all.maxY - away - thick, width: long, height: thick)
        }
    }
    private func setUpPanel() {
        let config = look.config
        panel.title = "Kalon"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.delegate = self
        panel.hasShadow = look.theme.shadow("bar", config)
        panel.alphaValue = config.num("bar", "opacity")
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, config.flag("bar", "fullscreen") ? .fullScreenAuxiliary : .fullScreenNone]
        Rehearsal.hide(panel)
    }
    /// Other programs can move any window. This one goes back.
    func windowDidMove(_: Notification) { if !hidesItself, panel.frame != home { panel.setFrame(home, display: true) } }
    private func addBackground() {
        let config = look.config
        let radius = config.num("bar", "radius")
        let corners = config.str("bar", "corners")
        func layered(_ view: NSView) -> CALayer {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            view.wantsLayer = true
            addSubview(view)
            view.layer!.cornerRadius = radius
            view.layer!.maskedCorners = Theme.corners(corners, flipped: view.isFlipped)
            return view.layer!
        }
        if config.flag("bar", "blur") {
            let glass = NSVisualEffectView()
            glass.material = .hudWindow
            glass.state = .active
            layered(glass).masksToBounds = true
        }
        let back = layered(NSView())
        let edge = look.theme.color(config.str("bar", "border"))
        back.backgroundColor = look.theme.color(config.str("bar", "background"), config.num("bar", "background_opacity")).cgColor
        if edge.alphaComponent > 0 {
            back.borderColor = edge.cgColor
            back.borderWidth = config.num("bar", "border_width")
        }
    }
    func remove() {
        slide?.invalidate()
        warm?.invalidate()
        guard panel.contentView === self else { return }  // the next one has the window now
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.25
            panel.animator().alphaValue = 0
        }) { [panel] in
            panel.orderOut(nil)
            panel.contentView = nil
        }
    }

    // MARK: layout
    /// Reads one source again. The bar is only laid out anew when that changed a widget's length.
    func refresh(_ source: Source) {
        var moved = false
        for widget in widgets where widget.kind.needs(widget.name, look.config).contains(where: { $0 === source }) {
            let before = widget.length
            widget.refresh()
            moved = moved || widget.length != before
        }
        if moved { place(animated: true) }
    }
    func place(animated: Bool) {
        let starts = plan()
        func apply() {
            for (group, at) in starts {
                let length = group.plan().length
                group.isHidden = length == 0
                if length > 0 { group.move(to: look.along(at + group.before, length), animated: animated) }
                group.arrange(animated: animated)
            }
        }
        guard animated else {
            apply()
            return
        }
        NSAnimationContext.runAnimationGroup {
            $0.duration = Double(look.config.num("bar", "animation"))
            $0.timingFunction = CAMediaTimingFunction(name: .easeOut)
            apply()
        }
    }
    /// Where every group starts. Long text gives way before anything can run under the notch or into its neighbour.
    private func plan() -> [(group: WidgetGroup, at: CGFloat)] {
        let gap = look.config.num("bar", "gap")
        let pad = look.config.num("bar", "padding")
        let total = look.vertical ? bounds.height : bounds.width
        func span(_ lane: [WidgetGroup]) -> CGFloat {
            let sizes = lane.map(\.size).filter { $0 > 0 }
            return sizes.reduce(0, +) + gap * CGFloat(max(0, sizes.count - 1))
        }
        func squeeze(_ lane: [WidgetGroup], into room: CGFloat, fromEnd: Bool = false) {
            let widgets = lane.flatMap(\.widgets)
            let workspaces = widgets.compactMap { $0 as? WorkspacesWidget }
            widgets.forEach {
                $0.limit = nil
                $0.crowded = false
            }
            workspaces.forEach { $0.compact = false }
            for widget in widgets where widget.kind.stretches {
                let over = span(lane) - room
                if over > 0 { widget.limit = max(44, widget.length - over) }
            }
            if span(lane) > room { workspaces.forEach { $0.compact = true } }
            // Still too much: those furthest from where the lane begins are left out, which beats lying on top of each other.
            for widget in fromEnd ? widgets : widgets.reversed() where span(lane) > room {
                widget.crowded = widget.length > 0 && widget.kind != ProblemKind.self  // the one thing that must be seen
            }
        }
        func row(_ lane: [WidgetGroup], from start: CGFloat) -> [(WidgetGroup, CGFloat)] {
            var at = start
            return lane.map { group in
                defer { if group.size > 0 { at += group.size + gap } }
                return (group, at)
            }
        }
        // Beside a notch the middle shares its half with the right side, which comes first.
        if let notch { squeeze(lanes.right, into: total - pad - notch.upperBound, fromEnd: true) }
        squeeze(lanes.center, into: notch.map { max(0, min(total / 3, total - pad - gap - $0.upperBound - span(lanes.right))) } ?? total / 3)
        let middle = span(lanes.center)
        let start: CGFloat
        let leftEnd: CGFloat
        let rightStart: CGFloat
        if let notch {  // the middle moves beside the notch
            start = notch.upperBound
            leftEnd = notch.lowerBound
            rightStart = notch.upperBound + (middle > 0 ? middle + gap : 0)
        } else if middle > 0 {
            start = (total - middle) / 2
            leftEnd = start - gap
            rightStart = start + middle + gap
        } else {  // each side may use what the other leaves
            start = total / 2
            squeeze(lanes.right, into: total - 2 * pad - gap - min(span(lanes.left), total / 2), fromEnd: true)
            leftEnd = total - pad - span(lanes.right) - gap
            rightStart = pad + min(span(lanes.left), leftEnd - pad) + gap
        }
        squeeze(lanes.left, into: leftEnd - pad)
        squeeze(lanes.right, into: total - pad - rightStart, fromEnd: true)
        return row(lanes.left, from: pad) + row(lanes.center, from: start) + row(lanes.right, from: total - pad - span(lanes.right))
    }
    /// The part of the bar behind the camera notch.
    private var notch: ClosedRange<CGFloat>? {
        guard position == "top", let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
            look.config.num("bar", "margin") < screen.safeAreaInsets.top
        else { return nil }
        return (left.maxX - home.minX - 6)...(right.minX - home.minX + 6)
    }

    // MARK: hiding at the edge
    private var hidesItself: Bool { look.config.flag("bar", "auto_hide") }
    /// Off the screen except for a strip two points wide, which notices the pointer.
    private var away: NSRect {
        let all = screen.frame
        switch position {
        case "bottom": return home.offsetBy(dx: 0, dy: all.minY + 2 - home.maxY)
        case "left": return home.offsetBy(dx: all.minX + 2 - home.maxX, dy: 0)
        case "right": return home.offsetBy(dx: all.maxX - 2 - home.minX, dy: 0)
        default: return home.offsetBy(dx: 0, dy: all.maxY - 2 - home.minY)
        }
    }
    private func show(_ on: Bool, after delay: Double) {
        guard hidesItself else { return }
        slide?.invalidate()
        slide = .scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            if !on, BarApp.shared.panels.isOpen || panel.frame.contains(NSEvent.mouseLocation) {
                show(false, after: 0.5)
                return
            }
            NSAnimationContext.runAnimationGroup {
                $0.duration = Double(self.look.config.num("bar", "animation"))
                $0.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.panel.animator().setFrame(on ? self.home : self.away, display: true)
            }
        }
    }

    // MARK: the mouse
    override func mouseEntered(with event: NSEvent) {
        AppleMenuBar.remind()
        show(true, after: 0.05)
        // A pointer that stays is likely to click, so the panel program gets ready.
        warm?.invalidate()
        warm = .scheduledTimer(withTimeInterval: 0.06, repeats: false) { _ in BarApp.shared.panels.prepare() }
        if MenuBarIconsSource.shared.running { MenuBarIconsSource.shared.look() }
    }
    override func mouseExited(with event: NSEvent) {
        show(false, after: 0.5)
        warm?.invalidate()
    }
    override func mouseUp(with event: NSEvent) { BarApp.shared.panels.close() }
    override func rightMouseDown(with event: NSEvent) { BarApp.shared.panels.openOwnMenu(in: self, at: convert(event.locationInWindow, from: nil)) }

    func widget(_ name: String) -> Widget? { widgets.first { $0.name == name && !$0.isHidden } }
    /// Opens another app's menu by name, for example from a shortcut.
    func openMenu(of app: String) { for case let widget as MenuBarIconsWidget in widgets { widget.open(app: app) } }
}
