import AppKit

/// One bar on one screen. Lays its widgets out along whichever edge it sits on.
final class Bar: NSView, NSWindowDelegate {
    let panel: NSPanel, screen: NSScreen, look: Look, position: String
    private let lanes: (left: [WidgetGroup], center: [WidgetGroup], right: [WidgetGroup])
    var groups: [WidgetGroup] { lanes.left + lanes.center + lanes.right }
    var widgets: [Widget] { groups.flatMap(\.widgets) }
    /// Where it stands, and where it waits while it hides.
    let home: NSRect
    private let away: NSRect
    private var slide: Timer?, warm: Timer?
    /// The hollow corners into the screen edge, and the window that shows them. Neither is there while the switch is off.
    private let curve: EdgeCurve?
    private var corners: CurveWindow?

    override var isFlipped: Bool { true }

    var name: String { look.config.name }

    /// `config` is what applies to this bar. Without a place it stands alone. The one that stood here before, if any, is taken away.
    init(screen: NSScreen, config: Config, theme: Theme, problem: String?, at spot: (home: NSRect, away: NSRect)? = nil, after old: Bar? = nil, beside: [CGRect] = []) {
        self.screen = screen
        position = config.str("bar", "position")
        let wish = BarPlaces.Wish(config)
        let spot = spot ?? BarPlaces([wish], on: screen.frame, notch: screen.safeAreaInsets.top).place(0) ?? (.zero, .zero)
        (home, away) = spot
        curve = EdgeCurve(config, bar: home, screen: screen.frame, beside: beside)
        look = Look(config: config, theme: theme, vertical: wish.isUpright, thickness: wish.isUpright ? home.width : home.height)
        let look = look
        if let problem { ProblemKind.problem = problem }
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
        addCorners()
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
        // The two points of one that hides lie under a bar that stands at its edge, whichever of the two came forward last.
        if hidesItself { panel.level = NSWindow.Level(rawValue: panel.level.rawValue - 1) }
    }
    /// Other programs can move any window. This one goes back.
    func windowDidMove(_: Notification) { if !hidesItself, panel.frame != home { panel.setFrame(home, display: true) } }
    private func addCorners() {
        guard let curve else { return }
        let window = CurveWindow(curve, look)
        window.alphaValue = hidesItself ? 0 : panel.alphaValue
        window.collectionBehavior = panel.collectionBehavior
        panel.addChildWindow(window, ordered: .above)  // over the bar's shadow, and it moves with the bar
        window.level = panel.level
        Rehearsal.hide(window)
        corners = window
    }
    private func dropCorners() {
        guard let corners else { return }
        corners.parent?.removeChildWindow(corners)
        corners.orderOut(nil)
        self.corners = nil
    }
    private func addBackground() {
        let config = look.config
        let radius = config.num("bar", "radius")
        let corners = config.str("bar", "corners")
        func layered(_ view: NSView) -> CALayer {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            view.wantsLayer = true
            addSubview(view)
            view.layer!.cornerRadius = curve?.rounded ?? radius
            view.layer!.maskedCorners = curve?.mask(flipped: view.isFlipped) ?? Theme.corners(corners, flipped: view.isFlipped)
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
        if edge.alphaComponent > 0, curve == nil {  // else the line goes around the curves too
            back.borderColor = edge.cgColor
            back.borderWidth = config.num("bar", "border_width")
        }
    }
    func remove() {
        slide?.invalidate()
        warm?.invalidate()
        guard panel.contentView === self else { return dropCorners() }  // the next one has the window now
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.25
            panel.animator().alphaValue = 0
            corners?.animator().alphaValue = 0
        }) { [self, panel] in
            dropCorners()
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
            moved = moved || widget.length != before || widget.crowded && widget.stays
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
        /// The room that those which have to be seen need in any case.
        func held(_ lane: [WidgetGroup]) -> CGFloat {
            lane.flatMap(\.widgets).filter { $0.stays && $0.length > 0 }.reduce(0) { $0 + $1.length + gap }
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
                widget.crowded = widget.length > 0 && !widget.stays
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
        if let notch { squeeze(lanes.right, into: total - pad - notch.upperBound - held(lanes.center), fromEnd: true) }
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
    fileprivate var hidesItself: Bool { look.config.flag("bar", "auto_hide") }
    /// Those that hide at the same edge come and go together, because only one of them lies under the pointer there.
    private var companions: [Bar] {
        BarApp.shared?.bars.filter { $0 === self || $0.hidesItself && $0.screen == screen && $0.position == position } ?? [self]
    }
    private func show(_ on: Bool, after delay: Double) {
        guard hidesItself else { return }
        slide?.invalidate()
        slide = .scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            if !on, BarApp.shared.panels.isOpen || companions.contains(where: { $0.panel.frame.holds(pointer: NSEvent.mouseLocation) }) {
                show(false, after: 0.5)
                return
            }
            NSAnimationContext.runAnimationGroup {
                $0.duration = Double(self.look.config.num("bar", "animation"))
                $0.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.panel.animator().setFrame(on ? self.home : self.away, display: true)
                self.corners?.animator().alphaValue = on ? self.panel.alphaValue : 0  // nothing of them stays in sight
            }
        }
    }

    // MARK: the mouse
    override func mouseEntered(with event: NSEvent) {
        AppleMenuBar.remind()
        companions.forEach { $0.show(true, after: 0.05) }
        // A pointer that stays is likely to click, so the panel program gets ready.
        warm?.invalidate()
        warm = .scheduledTimer(withTimeInterval: 0.06, repeats: false) { _ in BarApp.shared.panels.prepare() }
        if MenuBarIconsSource.shared.running { MenuBarIconsSource.shared.look() }
    }
    override func mouseExited(with event: NSEvent) {
        companions.forEach { $0.show(false, after: 0.5) }
        warm?.invalidate()
    }
    override func mouseUp(with event: NSEvent) { BarApp.shared.panels.close() }
    override func rightMouseDown(with event: NSEvent) { BarApp.shared.panels.openOwnMenu(in: self, at: convert(event.locationInWindow, from: nil)) }

    func widget(_ name: String) -> Widget? { widgets.first { $0.name == name && !$0.isHidden } }
    /// Whether somebody looking at the screen can see this widget here.
    func shows(_ name: String) -> Bool { !(hidesItself && panel.frame != home) && widget(name) != nil }
    /// Opens another app's menu by name, for example from a shortcut.
    func openMenu(of app: String) -> Bool { widgets.contains { ($0 as? MenuBarIconsWidget)?.open(app: app) == true } }
}

extension Bar {
    /// Every bar on every screen, each after the one of its name that was there. `old` keeps those that are no longer wanted.
    static func all(_ config: Config, _ theme: Theme, problem: String?, on screens: [NSScreen], hidden: Set<String> = [], after old: inout [Bar]) -> [Bar] {
        let wanted = config.barsOn
        return screens.enumerated().flatMap { number, screen -> [Bar] in
            let here = wanted.filter { $0.isOn(screen: screen.localizedName, isMain: number == 0) }
            let places = BarPlaces(here.map(BarPlaces.Wish.init), on: screen.frame, notch: screen.safeAreaInsets.top)
            let standing = here.indices.filter { !here[$0].flag("bar", "auto_hide") }.compactMap { places.place($0)?.home }
            let teller = teller(of: here.indices.filter { places.place($0) != nil }.map { here[$0] }, hidden)
            return here.enumerated().compactMap { index, own in
                guard let place = places.place(index) else { return nil }  // no room for it
                let last = old.firstIndex { $0.name == own.name && $0.screen.frame == screen.frame }.map { old.remove(at: $0) }
                return Bar(screen: screen, config: own, theme: theme, problem: own.name == teller ? problem : nil, at: place, after: last, beside: standing.filter { $0 != place.home })
            }
        }
    }
    /// The bar that says what is wrong with the settings: the first that is in sight all the time, or else the first in sight.
    private static func teller(of bars: [Config], _ hidden: Set<String>) -> String? {
        let seen = bars.filter { !hidden.contains($0.name) }
        return (seen.first { !$0.flag("bar", "auto_hide") } ?? seen.first ?? bars.first)?.name
    }
    /// The bar with the widget that opens this panel, named or by what a click on it does. Otherwise the main one, or the first there is.
    static func opening(_ kind: String, _ widget: String?, in bars: [Bar]) -> Bar? {
        let page = "panel." + kind
        let panel = "panel." + (kind.split(separator: ".").first ?? "")
        let ways: [(Widget) -> Bool] = [{ $0.name == widget ?? kind }, { $0.action("click") == page }, { $0.action("click") == panel }]
        for way in ways { if let bar = bars.first(where: { $0.widgets.contains { !$0.isHidden && way($0) } }) { return bar } }
        return bars.first { $0.name == Config.main } ?? bars.first
    }
    var standing: Standing { Standing(frame: home, edge: position) }
    /// Like in the full screen of macOS: a bar that the person wants to see there stays.
    func makesWay(for covered: Set<CGDirectDisplayID>) -> Bool { !look.config.flag("bar", "fullscreen") && screen.number.map(covered.contains) == true }
    /// How much of each edge the bars keep for themselves, on the screen where it is most. One that hides needs none.
    static func room(_ bars: [Bar]) -> WindowRoom.Edges {
        bars.filter { !$0.hidesItself }.reduce(into: [:]) {
            $0[$1.position] = max($0[$1.position] ?? 0, Double(BarPlaces.reach($1.home, $1.position, $1.screen.frame)))
        }
    }
}

/// Which bars the person has put out of sight, until the next start.
struct OutOfSight {
    private(set) var names: Set<String> = []
    /// All bars that are switched on, or the one of this name. All go while one is still there, and all come back when none is.
    mutating func turn(_ name: String?, of all: [String]) {
        let asked = name.map { name in all.filter { $0 == name } } ?? all
        names = asked.allSatisfy(names.contains) ? names.subtracting(asked) : names.union(asked)
    }
    /// A bar that was switched off is there again when it is switched on.
    mutating func forget(allBut on: [String]) { names.formIntersection(on) }
}
