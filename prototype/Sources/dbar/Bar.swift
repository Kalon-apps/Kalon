import AppKit

final class BarWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to: NSScreen?) -> NSRect { r }
}

/// One bar on one screen. Lays its widgets out along whichever edge it sits on.
final class Bar: NSView {
    let window_: BarWindow, screen: NSScreen, look: Look, position: String
    private var groups: [String: [Group]] = [:]
    override var isFlipped: Bool { true }

    /// Widgets that sit together: one shared box, with their own spacing inside.
    final class Group: NSView {
        let look: Look, name: String?, widgets: [Widget], box = CALayer(), height: CGFloat, fold: String
        private(set) var open = false; private var turn: Timer?
        private var lines: [CALayer] = []
        override var isFlipped: Bool { true }
        init(_ name: String?, _ names: [String], _ look: Look) {
            self.look = look; self.name = name; let c = look.config; fold = c.box(name, "fold") as? String ?? "never"
            height = number(c.box(name, "height")) ?? look.thickness - c.num("style", "inset") * 2
            widgets = names.map { n in switch c.type(n) { case "workspaces": return WorkspacesWidget(n, look); case "tray": return TrayWidget(n, look); case "spacer": return SpacerWidget(n, look); default: return ContentWidget(n, look) } }
            super.init(frame: .zero); wantsLayer = true; layer?.addSublayer(box); box.zPosition = -1
            if name == nil, names.count == 1 { box.isHidden = true }                            // it draws its own box
            box.backgroundColor = look.theme.color(c.box(name, "background") as? String ?? "none", (number(c.box(name, "background_opacity")) ?? 1) * c.through).cgColor
            box.cornerRadius = min(number(c.box(name, "radius")) ?? 0, height / 2); box.maskedCorners = Theme.corners(c.box(name, "corners") as? String ?? "all", flipped: true)
            if color("border").alphaComponent > 0 { box.borderColor = color("border").cgColor; box.borderWidth = number(c.box(name, "border_width")) ?? 1 }
            alphaValue = number(name.flatMap { c.root.get(["group", $0, "opacity"]) }) ?? 1
            widgets.forEach { addSubview($0); $0.refresh() }
            if fold != "never" { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
        }
        override func mouseEntered(with e: NSEvent) { unfold(true, after: Double(number(look.config.box(name, "fold_delay")) ?? 0.1)) }
        override func mouseExited(with e: NSEvent) { unfold(false, after: 0.3) }
        private func unfold(_ on: Bool, after: Double) {
            guard fold != "never" else { return }
            turn?.invalidate(); turn = .scheduledTimer(withTimeInterval: after, repeats: false) { [weak self] _ in guard let self, self.open != on else { return }; self.open = on; (self.window?.contentView as? Bar)?.place(animated: true) }
        }
        /// The widgets on show now: all of them, or only one while the group is folded.
        private var visible: [Widget] {
            if name != nil, look.config.box(name, "enabled") as? Bool == false { return [] }
            let l = widgets.filter { $0.allowed && $0.length > 0 }
            return fold == "never" || open ? l : fold == "last" ? Array(l.suffix(1)) : Array(l.prefix(1))
        }
        required init?(coder: NSCoder) { nil }
        private func color(_ k: String) -> NSColor { look.theme.color(look.config.box(name, k) as? String ?? "none") }
        func edge(_ k: String, _ side: String) -> CGFloat { Config.edge({ look.config.box(name, $0) }, k, side) }
        /// Where each visible widget starts, and the whole length.
        func plan() -> (starts: [(Widget, CGFloat)], length: CGFloat) {
            var at = edge("padding", "start"), out: [(Widget, CGFloat)] = [], n = 0
            for w in visible {
                if n > 0 { at += name == nil ? 0 : Config.space(look.config.box(name, "gap"), n - 1) }
                at += w.edge("margin", "before"); out.append((w, at)); at += w.length + w.edge("margin", "after"); n += 1
            }
            return (out, out.isEmpty ? 0 : at + edge("padding", "end"))
        }
        func arrange(animated: Bool) {
            let p = plan(), full = look.vertical ? NSRect(x: 0, y: 0, width: look.thickness, height: p.length) : NSRect(x: 0, y: 0, width: p.length, height: look.thickness), cut = (look.thickness - height) / 2
            CATransaction.begin(); CATransaction.setDisableActions(!animated); CATransaction.setAnimationDuration(Double(look.config.num("bar", "animation")))
            box.frame = look.vertical ? full.insetBy(dx: cut, dy: 0) : full.insetBy(dx: 0, dy: cut)
            lines.forEach { $0.removeFromSuperlayer() }; lines = []
            let rule = color("separator")
            if rule.alphaComponent > 0 {
                for i in p.starts.indices.dropFirst() {
                    let before = p.starts[i - 1], x = ((before.1 + before.0.length) + p.starts[i].1) / 2, l = CALayer(), long = height * 0.5, y = (look.thickness - long) / 2
                    l.backgroundColor = rule.cgColor; l.frame = look.vertical ? NSRect(x: y, y: x - 0.5, width: long, height: 1) : NSRect(x: x - 0.5, y: y, width: 1, height: long); layer?.addSublayer(l); lines.append(l)
                }
            }
            CATransaction.commit()
            let on = p.starts.map(\.0); for w in widgets { w.isHidden = !on.contains { $0 === w } }
            for (w, x) in p.starts {
                let f = look.vertical ? NSRect(x: 0, y: x, width: look.thickness, height: w.length) : NSRect(x: x, y: 0, width: w.length, height: look.thickness)
                if w.frame != f { (animated && w.frame.width > 0 ? w.animator() : w).frame = f }
            }
        }
    }

    init(screen: NSScreen, config: Config, theme: Theme) {
        self.screen = screen
        position = config.str("bar", "position")
        let vertical = position == "left" || position == "right", thickness = config.num("bar", "thickness") + (vertical ? 6 : 0)
        look = Look(config: config, theme: theme, vertical: vertical, thickness: thickness)
        let f = screen.frame, m = config.num("bar", "margin"), e = config.num("bar", "margin_ends")
        let frame: NSRect
        switch position {
        case "bottom": frame = NSRect(x: f.minX + e, y: f.minY + m, width: f.width - 2 * e, height: thickness)
        case "left": frame = NSRect(x: f.minX + m, y: f.minY + e, width: thickness, height: f.height - 2 * e - screen.safeAreaInsets.top)
        case "right": frame = NSRect(x: f.maxX - m - thickness, y: f.minY + e, width: thickness, height: f.height - 2 * e - screen.safeAreaInsets.top)
        default: frame = NSRect(x: f.minX + e, y: f.maxY - m - thickness, width: f.width - 2 * e, height: thickness)
        }
        window_ = BarWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init(frame: NSRect(origin: .zero, size: frame.size))
        window_.isOpaque = false; window_.backgroundColor = .clear; window_.hasShadow = config.flag("bar", "shadow")
        window_.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1); window_.hidesOnDeactivate = false
        window_.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, config.flag("bar", "fullscreen") ? .fullScreenAuxiliary : .fullScreenNone]; window_.alphaValue = config.num("bar", "opacity"); window_.title = "dbar"

        wantsLayer = true
        let radius = config.num("bar", "radius"), corners = Theme.corners(config.str("bar", "corners"), flipped: false)
        if config.flag("bar", "blur") {
            let v = NSVisualEffectView(frame: bounds); v.material = .hudWindow; v.state = .active; v.autoresizingMask = [.width, .height]
            v.wantsLayer = true; v.layer?.cornerRadius = radius; v.layer?.maskedCorners = Theme.corners(config.str("bar", "corners"), flipped: v.isFlipped); v.layer?.masksToBounds = true; addSubview(v)
        }
        let back = NSView(frame: bounds); back.wantsLayer = true; back.autoresizingMask = [.width, .height]; addSubview(back)
        back.layer?.backgroundColor = theme.color(config.str("bar", "background"), config.num("bar", "background_opacity")).cgColor; back.layer?.cornerRadius = radius; back.layer?.maskedCorners = corners
        let border = theme.color(config.str("bar", "border"))
        if border.alphaComponent > 0 { back.layer?.borderColor = border.cgColor; back.layer?.borderWidth = config.num("bar", "border_width") }

        for side in ["left", "center", "right"] {
            var list = config.groups(side)
            if side == "right", AppDelegate.shared.problem != nil { list.insert((nil, ["error"]), at: 0) }
            groups[side] = list.map { let g = Group($0.name, $0.widgets, look); addSubview(g); return g }
        }
        window_.contentView = self; place(animated: false); home = frame; if config.flag("bar", "auto_hide") { window_.setFrame(away, display: false) }; window_.orderFrontRegardless()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    // MARK: hiding at the edge
    private var home = NSRect.zero, slide: Timer?
    /// Off the screen except for a strip two points wide, which notices the pointer.
    private var away: NSRect {
        let f = screen.frame; var r = home
        switch position { case "bottom": r.origin.y = f.minY + 2 - r.height; case "left": r.origin.x = f.minX + 2 - r.width; case "right": r.origin.x = f.maxX - 2; default: r.origin.y = f.maxY - 2 }
        return r
    }
    private func show(_ on: Bool, after: Double) {
        guard look.config.flag("bar", "auto_hide") else { return }
        slide?.invalidate(); slide = .scheduledTimer(withTimeInterval: after, repeats: false) { [weak self] _ in
            guard let self else { return }
            if !on, AppDelegate.shared.panels.isOpen || self.window_.frame.contains(NSEvent.mouseLocation) { self.show(false, after: 0.5); return }
            NSAnimationContext.runAnimationGroup { $0.duration = Double(self.look.config.num("bar", "animation")); $0.timingFunction = CAMediaTimingFunction(name: .easeOut); self.window_.animator().setFrame(on ? self.home : self.away, display: true) }
        }
    }
    override func mouseExited(with e: NSEvent) { show(false, after: 0.5) }

    func refresh(_ t: Topic) {
        var hit = false
        for w in groups.values.flatMap({ $0 }).flatMap(\.widgets) where w.topic == t { w.refresh(); hit = true }
        if hit { place(animated: true) }
    }

    private func size(_ g: Group) -> CGFloat { let l = g.plan().length; return l == 0 ? 0 : l + margin(g, "before") + margin(g, "after") }
    private func margin(_ g: Group, _ side: String) -> CGFloat { g.name == nil ? 0 : g.edge("margin", side) }

    func place(animated: Bool) {
        let c = look.config, gap = c.num("bar", "gap"), pad = c.num("bar", "padding"), total = look.vertical ? bounds.height : bounds.width
        var starts: [(Group, CGFloat)] = []
        func span(_ list: [Group]) -> CGFloat { let s = list.map(size).filter { $0 > 0 }; return s.reduce(0, +) + gap * CGFloat(max(0, s.count - 1)) }
        func run(_ list: [Group], from: CGFloat) { var x = from; for g in list { starts.append((g, x)); let s = size(g); if s > 0 { x += s + gap } } }
        let l = groups["left"]!, m = groups["center"]!, r = groups["right"]!

        // The notch, in bar coordinates, when the bar runs behind it.
        var notch: (CGFloat, CGFloat)?
        if position == "top", let a = screen.auxiliaryTopLeftArea, let b = screen.auxiliaryTopRightArea, c.num("bar", "margin") < screen.safeAreaInsets.top {
            notch = (a.maxX - window_.frame.minX - 6, b.minX - window_.frame.minX + 6)
        }
        // Long text gives way before anything can run under the notch or into its neighbour.
        func squeeze(_ list: [Group], into room: CGFloat) {
            for w in list.flatMap(\.widgets) { w.limit = nil; (w as? WorkspacesWidget)?.compact = false }
            for w in list.flatMap(\.widgets) where w.flexible { let over = span(list) - room; if over > 0 { w.limit = max(44, w.length - over) } }
            if span(list) > room { for case let w as WorkspacesWidget in list.flatMap(\.widgets) { w.compact = true } }
        }
        // With nothing in the middle and no notch, each side may use whatever the other leaves.
        let middle = span(m), free = middle == 0 && notch == nil
        squeeze(l, into: (notch?.0 ?? (free ? total - span(r) - pad - gap : (total - middle) / 2)) - pad)
        squeeze(r, into: total - pad - (notch?.1 ?? (free ? pad + span(l) + gap : (total + middle) / 2)))
        run(l, from: pad); run(r, from: total - pad - span(r))
        run(m, from: notch.map { $0.1 } ?? (total - span(m)) / 2)

        let apply = {
            for (g, x) in starts {
                let n = g.plan().length, at = x + self.margin(g, "before")
                let f = self.look.vertical ? NSRect(x: 0, y: at, width: self.look.thickness, height: n) : NSRect(x: at, y: 0, width: n, height: self.look.thickness)
                g.isHidden = n == 0
                if g.frame != f { (animated && g.frame.width > 0 ? g.animator() : g).frame = f }
                g.arrange(animated: animated)
            }
        }
        if animated { NSAnimationContext.runAnimationGroup { $0.duration = Double(c.num("bar", "animation")); $0.timingFunction = CAMediaTimingFunction(name: .easeOut); apply() } } else { apply() }
    }

    /// Opens another app's tray menu by name, e.g. from a hotkey: dbar do tray.Tailscale
    func openTray(_ name: String) { for case let w as TrayWidget in groups.values.flatMap({ $0 }).flatMap(\.widgets) { w.open(name) } }

    /// Prototype testing: sends a real mouse event through the window, at a percentage along the widget.
    func click(_ name: String, at percent: Double, button: String) {
        if button == "enter" || button == "leave" {                              // the pointer arriving or leaving, without moving the real one
            let e = NSEvent.enterExitEvent(with: button == "enter" ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window_.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
            let all = groups.values.flatMap { $0 }; var hit: [NSView] = name == "bar" ? [self] : []
            for g in all where g.name == name { hit.append(g) }
            for w in all.flatMap(\.widgets) where w.name == name { hit.append(w) }
            hit.forEach { button == "enter" ? $0.mouseEntered(with: e) : $0.mouseExited(with: e) }; return
        }
        guard let w = groups.values.flatMap({ $0 }).flatMap(\.widgets).first(where: { $0.name == name }) else { return }
        let b = w.bounds, p = w.convert(look.vertical ? NSPoint(x: b.midX, y: b.height * percent / 100) : NSPoint(x: b.width * percent / 100, y: b.midY), to: nil)
        for t: NSEvent.EventType in button == "right" ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
            window_.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window_.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }
    override func mouseEntered(with e: NSEvent) { show(true, after: 0.05); DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { TraySource.shared.capture() } }
    override func rightMouseDown(with e: NSEvent) { NSMenu.popUpContextMenu(AppDelegate.shared.menu(), with: e, for: self) }
}
