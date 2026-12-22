import AppKit

enum Icons {
    /// An SF Symbol by name, the drawn Bluetooth mark, or nil when the name is really a text glyph.
    static func image(_ name: String, size: CGFloat, color: NSColor, level: Double = 1, solid: Bool = false) -> NSImage? {
        if name == "bluetooth" { return bluetooth(size, color) }
        let c = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(solid ? .init(paletteColors: [color]) : .init(hierarchicalColor: color))
        return NSImage(systemSymbolName: name, variableValue: level, accessibilityDescription: nil)?.withSymbolConfiguration(c)
    }
    static func bluetooth(_ size: CGFloat, _ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: size * 0.8, height: size * 1.15), flipped: false) { r in
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: r.width * x, y: r.height * y) }
            let b = NSBezierPath(); b.move(to: p(0.12, 0.28)); b.line(to: p(0.85, 0.72)); b.line(to: p(0.5, 0.95)); b.line(to: p(0.5, 0.05)); b.line(to: p(0.85, 0.28)); b.line(to: p(0.12, 0.72))
            b.lineWidth = max(1.2, size / 9); b.lineJoinStyle = .round; b.lineCapStyle = .round; color.setStroke(); b.stroke(); return true
        }
    }
    static func tinted(_ i: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: i.size, flipped: false) { r in i.draw(in: r); color.set(); r.fill(using: .sourceIn); return true }
    }
    static func gray(_ i: NSImage, size: CGFloat) -> NSImage {
        let n = Int(size * 2)
        var r = NSRect(x: 0, y: 0, width: n, height: n)
        guard let cg = i.cgImage(forProposedRect: &r, context: nil, hints: nil),
              let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return i }
        c.interpolationQuality = .high; c.draw(cg, in: r)
        let p = c.data!.assumingMemoryBound(to: UInt8.self)
        for k in stride(from: 0, to: n * n * 4, by: 4) {
            let l = UInt8((Int(p[k]) * 54 + Int(p[k + 1]) * 183 + Int(p[k + 2]) * 19) >> 8); p[k] = l; p[k + 1] = l; p[k + 2] = l
        }
        return NSImage(cgImage: c.makeImage()!, size: NSSize(width: size, height: size))
    }
}

extension Icons {
    static func fit(_ i: NSImage, height: CGFloat, width: CGFloat) -> NSImage {
        let k = min(height / i.size.height, width / i.size.width), c = i.copy() as! NSImage
        c.size = NSSize(width: i.size.width * k, height: i.size.height * k); return c
    }
    /// Last resort for an app with no readable icon: its first letter in a thin rounded square.
    static func letter(_ name: String, size: CGFloat, color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let b = NSBezierPath(roundedRect: r.insetBy(dx: 0.8, dy: 0.8), xRadius: 4.5, yRadius: 4.5); b.lineWidth = 1.3; color.setStroke(); b.stroke()
            let t = NSAttributedString(string: String(name.prefix(1)).uppercased(), attributes: [.font: NSFont.systemFont(ofSize: size * 0.58, weight: .bold), .foregroundColor: color]), s = t.size()
            t.draw(at: NSPoint(x: r.midX - s.width / 2, y: r.midY - s.height / 2)); return true
        }
    }
    static func battery(_ percent: Int, charging: Bool, color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 25, height: 12), flipped: false) { r in
            let body = NSRect(x: 0.6, y: 0.6, width: 21.8, height: 10.8), shell = NSBezierPath(roundedRect: body, xRadius: 3.6, yRadius: 3.6)
            color.withAlphaComponent(0.45).set(); shell.lineWidth = 1.1; shell.stroke()
            NSBezierPath(roundedRect: NSRect(x: 23.4, y: 4, width: 1.5, height: 4), xRadius: 0.75, yRadius: 0.75).fill()
            color.set(); let full = body.insetBy(dx: 1.8, dy: 1.8)
            NSBezierPath(roundedRect: NSRect(x: full.minX, y: full.minY, width: max(2.5, full.width * CGFloat(percent) / 100), height: full.height), xRadius: 2, yRadius: 2).fill()
            if charging, let bolt = Icons.image("bolt.fill", size: 9.5, color: color), let g = NSGraphicsContext.current {
                let b = NSRect(x: body.midX - bolt.size.width / 2, y: r.midY - bolt.size.height / 2, width: bolt.size.width, height: bolt.size.height)
                g.compositingOperation = .destinationOut; bolt.draw(in: b.insetBy(dx: -1.6, dy: -1.6), from: .zero, operation: .destinationOut, fraction: 1)
                bolt.draw(in: b, from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
    }
}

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

struct Content { var icon: String?, image: NSImage?, text = "", detail = "", detailFirst = false, level = 1.0, color: String?, value: Int?, hint: String? }

/// An icon and/or text. On a vertical bar the icon sits above the text.
final class ContentWidget: Widget {
    private var content: Content?, icon: NSImage?, text = NSAttributedString()
    override var topic: Topic { type == "control" ? .volume : super.topic }
    override var flexible: Bool { type == "music" || type == "app" }

    private var last: Int?, reveal: Timer?
    private var mode: String { look.config.own(name, "text") as? String ?? "always" }
    override func pointedChanged() { if mode == "hover" { refresh(); (window?.contentView as? Bar)?.place(animated: true) } }
    /// text = "always", "hover", "never", or "changing": volume and brightness show their number only while it changes.
    private func words(_ c: Content) -> String {
        if mode == "never" || (mode == "hover" && !pointed) { return "" }
        guard mode == "changing", let v = c.value else { return c.text }
        if let l = last, l != v {
            reveal?.invalidate(); reveal = .scheduledTimer(withTimeInterval: 1.4, repeats: false) { [weak self] _ in
                guard let self else { return }; self.reveal = nil; self.refresh(); (self.window?.contentView as? Bar)?.place(animated: true)
            }
        }
        last = v; return reveal == nil ? "" : c.text
    }

    override func refresh() {
        let c = Self.content(type, name, look); content = c; icon = nil; text = NSAttributedString()
        guard let c else { needsDisplay = true; return }
        let tint = c.color.map(look.theme.color) ?? color("foreground"), iconTint = c.color == nil && look.config.style(name, "icon_color") != nil ? color("icon_color") : tint, size = look.config.snum(name, "icon_size")
        var words = words(c)
        if look.config.own(name, "show_icon") as? Bool == false { icon = nil }
        else if let i = c.image, look.config.own(name, "icon") == nil { icon = i } else if let n = look.config.own(name, "icon") as? String ?? c.icon, n != "none" {
            icon = Icons.image(n, size: size, color: iconTint, level: c.level); if icon == nil { words = n + (words.isEmpty ? "" : " " + words) }
        }
        if look.config.own(name, "text") as? Bool == false { words = "" }
        if let l = look.config.own(name, "label") as? String, !l.isEmpty, !look.vertical { words = words.isEmpty && mode != "always" ? words : l + (words.isEmpty ? "" : " " + words) }
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail; if look.vertical { para.alignment = .center; para.lineBreakMode = .byClipping }
        let main: [NSAttributedString.Key: Any] = [.font: look.config.font(name, scale: look.vertical && type != "clock" ? 0.78 : 1), .foregroundColor: tint, .paragraphStyle: para]
        let line = NSMutableAttributedString(string: words, attributes: main)
        if !c.detail.isEmpty, !words.isEmpty {
            let d = NSAttributedString(string: c.detailFirst ? c.detail + "  " : "  " + c.detail, attributes: main.merging([.foregroundColor: color("detail"), .font: look.config.font(name, prefix: "detail_")]) { $1 })
            c.detailFirst ? line.insert(d, at: 0) : line.append(d)
        }
        text = line
        toolTip = look.config.style(name, "tooltip") as? Bool == false ? nil : c.hint ?? (type == "music" ? "\(c.text)\n\(c.detail)" : nil)
        needsDisplay = true
    }
    private var gap: CGFloat { icon != nil && text.length > 0 ? (look.vertical ? 2 : look.config.snum(name, "icon_gap")) : 0 }
    private var iconSize: NSSize { icon?.size ?? .zero }
    private var textSize: NSSize { text.length == 0 ? .zero : text.boundingRect(with: NSSize(width: 2000, height: 2000), options: .usesLineFragmentOrigin).size }
    override var length: CGFloat {
        guard content != nil, icon != nil || text.length > 0 else { return 0 }
        let pad = edge("padding", "start") + edge("padding", "end"), least = look.config.snum(name, "min_width")
        if look.vertical { return max(least, iconSize.height + gap + textSize.height + pad).rounded(.up) }
        let cap = look.config.own(name, "max_width") as? Double ?? (flexible ? 260 : 600)
        return min(max(least, iconSize.width + gap + textSize.width + pad).rounded(.up), CGFloat(cap), limit ?? .infinity)
    }
    override func draw(_ r: NSRect) {
        let t = textSize, i = iconSize, start = edge("padding", "start"), end = edge("padding", "end")
        let pad = start + max(0, (bounds.width - start - end - i.width - gap - t.width) / 2)      // centred when min_width leaves room
        let nudge = NSAffineTransform(); nudge.translateX(by: look.vertical ? offset : 0, yBy: look.vertical ? 0 : offset); nudge.concat()
        if look.vertical {
            var y = (bounds.height - i.height - gap - t.height) / 2
            icon?.draw(in: NSRect(x: (bounds.width - i.width) / 2, y: y, width: i.width, height: i.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            y += i.height + gap; text.draw(with: NSRect(x: 0, y: y, width: bounds.width, height: t.height + 1), options: .usesLineFragmentOrigin)
        } else {
            let after = look.config.style(name, "icon_side") as? String == "after" && t.width > 0, room = max(0, bounds.width - pad - i.width - gap - end + 1)
            icon?.draw(in: NSRect(x: after ? pad + min(t.width, room) + gap : pad, y: (bounds.height - i.height) / 2, width: i.width, height: i.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            let x = after ? pad : pad + i.width + gap
            text.draw(with: NSRect(x: x, y: (bounds.height - t.height) / 2, width: room, height: t.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    /// What each built-in widget shows. nil hides it completely.
    static func content(_ type: String, _ name: String, _ look: Look) -> Content? {
        let s = Store.shared, c = look.config, v = look.vertical
        switch type {
        case "clock":
            func show(_ s: String) -> String { let f = DateFormatter(); f.dateFormat = s; if let z = c.own(name, "timezone") as? String, let t = TimeZone(identifier: z) { f.timeZone = t }; return f.string(from: Date()) }
            if v { return Content(text: show(c.own(name, "vertical_format") as? String ?? "HH\nmm")) }
            let parts = (c.own(name, "format") as? String ?? "EEE d MMM|HH:mm").components(separatedBy: "|")     // before the | is quieter
            return parts.count > 1 ? Content(text: show(parts[1]), detail: show(parts[0]), detailFirst: true) : Content(text: show(parts[0]))
        case "battery":
            guard let b = s.battery else { return nil }
            let hide = c.own(name, "hide_when") as? String
            if hide == "plugged in" && b.plugged || hide == "full" && b.percent >= 100 { return nil }
            let low = Double(b.percent) <= c.own(name, "low") as? Double ?? 15 && !b.plugged, charge = c.own(name, "charging_color") as? String ?? "none"
            let color = low ? c.own(name, "low_color") as? String ?? "error" : b.plugged && charge != "none" ? charge : nil
            let time = b.minutes > 0 ? String(format: "%d:%02d", b.minutes / 60, b.minutes % 60) : nil
            let words = c.own(name, "value") as? String == "time left" ? time ?? "\(b.percent)%" : v ? "\(b.percent)" : "\(b.percent)%"
            let hint = "\(b.percent)%" + (time.map { b.plugged ? ", full in \($0)" : ", \($0) left" } ?? "")
            if c.own(name, "icon_style") as? String == "symbol" { return Content(icon: b.plugged ? "battery.100percent.bolt" : "battery.\([0, 25, 50, 75, 100].min { abs($0 - b.percent) < abs($1 - b.percent) }!)percent", text: words, color: color, hint: hint) }
            return Content(image: Icons.battery(b.percent, charging: b.plugged, color: look.theme.color(color ?? c.sstr(name, "foreground"))), text: words, color: color, hint: hint)
        case "wifi":
            let w = s.wifi
            return Content(icon: w.on ? (w.connected ? "wifi" : "wifi.exclamationmark") : "wifi.slash", text: v || c.own(name, "show_name") as? Bool != true ? "" : w.name ?? "",
                           level: max(0.3, min(1, Double(w.rssi + 90) / 40)))
        case "bluetooth":
            let on = s.btDevices.filter(\.connected)
            if on.isEmpty, c.own(name, "hide_when") as? String == "nothing connected" { return nil }
            return Content(icon: "bluetooth", text: on.isEmpty || v ? "" : on.count == 1 ? on[0].battery.map { "\($0)%" } ?? "" : "\(on.count)", color: s.btOn ? nil : "on_surface_variant/0.45")
        case "volume":
            return Content(icon: s.muted || s.volume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", text: v ? "\(Int((s.volume * 100).rounded()))" : "\(Int((s.volume * 100).rounded()))%", level: Double(s.volume), value: Int((s.volume * 100).rounded()) * (s.muted ? -1 : 1))
        case "brightness":
            let n = Int((s.brightness * 100).rounded())
            return Content(icon: n < 35 ? "sun.min.fill" : "sun.max.fill", text: v ? "\(n)" : "\(n)%", value: n)
        case "music":
            guard let m = s.music, m.playing || c.own(name, "hide_when") as? String != "paused" else { return nil }
            let artist = c.own(name, "artist") as? String ?? "after", art = c.own(name, "art") as? Bool ?? true
            return Content(icon: m.playing ? "waveform" : "pause.fill", image: m.art.flatMap { m.playing && art ? round($0, CGFloat(c.own(name, "art_size") as? Double ?? 18), CGFloat(c.own(name, "art_radius") as? Double ?? 4.5)) : nil }, text: v ? "" : m.title, detail: artist == "hidden" ? "" : m.artist, detailFirst: artist == "before", color: m.playing ? nil : "on_surface_variant")
        case "app":
            guard let a = s.app else { return nil }
            return Content(image: a.icon.map { let i = $0.copy() as! NSImage; i.size = NSSize(width: 16, height: 16); return i }, text: v ? "" : a.localizedName ?? "")
        case "privacy":
            let watch = c.own(name, "watch") as? String ?? "both", p = s.privacy, mic = !p.mic.isEmpty && watch != "camera", cam = p.camera && watch != "microphone"
            let idle = c.own(name, "hide_idle") as? Bool ?? true; if idle && !mic && !cam { return nil }
            func one(_ on: Bool, _ n: String) -> NSImage? { on || !idle ? Icons.image(n, size: c.snum(name, "icon_size"), color: look.theme.color(c.own(name, on ? "active_color" : "idle_color") as? String ?? "error"), solid: true) : nil }
            let parts = [watch != "camera" ? one(mic, "mic.fill") : nil, watch != "microphone" ? one(cam, "video.fill") : nil].compactMap { $0 }
            let hint = [mic ? "Microphone: \(p.mic.joined(separator: ", "))" : nil, cam ? "Camera is on" : nil].compactMap { $0 }.joined(separator: "\n")
            return Content(image: row(parts, CGFloat(c.own(name, "gap") as? Double ?? 5), v), text: mic && !v && c.own(name, "show_app") as? Bool == true ? p.mic.joined(separator: ", ") : "", hint: hint.isEmpty ? "Microphone and camera are off" : hint)
        case "text": return Content(text: c.own(name, "content") as? String ?? "Text")
        case "control": return Content(icon: "switch.2")
        case "script", "extension":
            guard let o = s.scripts[name], !(o.text.isEmpty && o.icon == nil) else { return nil }
            return Content(icon: o.icon, text: v && o.text.count > 4 && (o.icon ?? c.own(name, "icon") as? String) != nil ? "" : o.text, color: o.color)
        case "error": return Content(icon: "exclamationmark.triangle.fill", text: v ? "" : AppDelegate.shared.problem ?? "", color: "error")
        default: return Content(icon: "questionmark.square.dashed", text: v ? "" : name, color: "error")
        }
    }
    /// Several icons side by side, or stacked on a vertical bar.
    private static func row(_ l: [NSImage], _ gap: CGFloat, _ vertical: Bool) -> NSImage {
        let w = l.map(\.size.width), h = l.map(\.size.height), space = gap * CGFloat(max(0, l.count - 1))
        let z = vertical ? NSSize(width: w.max() ?? 0, height: h.reduce(space, +)) : NSSize(width: w.reduce(space, +), height: h.max() ?? 0)
        return NSImage(size: z, flipped: false) { r in
            var at: CGFloat = 0
            for i in l { i.draw(in: vertical ? NSRect(x: (r.width - i.size.width) / 2, y: r.height - at - i.size.height, width: i.size.width, height: i.size.height) : NSRect(x: at, y: (r.height - i.size.height) / 2, width: i.size.width, height: i.size.height)); at += (vertical ? i.size.height : i.size.width) + gap }
            return true
        }
    }
    private static func round(_ i: NSImage, _ size: CGFloat, _ radius: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            NSBezierPath(roundedRect: r, xRadius: min(radius, size / 2), yRadius: min(radius, size / 2)).addClip(); i.draw(in: r); return true
        }
    }
}

/// Empty space of a chosen width.
final class SpacerWidget: Widget {
    override var hovers: Bool { false }
    override var length: CGFloat { CGFloat(look.config.own(name, "width") as? Double ?? 16) }
}

/// 1…10 with a highlight that slides to the current workspace. Each state (focused, occupied, empty) can have its own look.
final class WorkspacesWidget: Widget {
    private final class Numbers: NSView {
        var paint: () -> Void = {}
        override var isFlipped: Bool { true }
        override func draw(_: NSRect) { paint() }
        override func hitTest(_: NSPoint) -> NSView? { nil }
    }
    private let pill = CALayer(), numbers = Numbers()
    private var shown: [Workspace] = [], cells: [NSRect] = [], total: CGFloat = 0, placed = false
    override var hovers: Bool { false }
    /// Set when the bar is too short for everything: empty workspaces give way.
    var compact = false { didSet { if compact != oldValue { refresh() } } }
    private var c: Config { look.config }
    private var style: String { c.own(name, "style") as? String ?? "numbers" }
    override var length: CGFloat { total }
    private func state(_ w: Workspace) -> String { w.focused ? "focused" : w.windows > 0 ? "occupied" : "empty" }

    override init(_ name: String, _ look: Look) {
        super.init(name, look)
        layer?.addSublayer(pill); addSubview(numbers); numbers.autoresizingMask = [.width, .height]
        numbers.wantsLayer = true; numbers.paint = { [weak self] in self?.paint() }
        pill.backgroundColor = look.theme.color(c.sstr(name, "background", "focused"), c.snum(name, "background_opacity", "focused")).cgColor
        let edge = color("border", "focused"); if edge.alphaComponent > 0 { pill.borderColor = edge.cgColor; pill.borderWidth = c.snum(name, "border_width", "focused") }
    }
    required init?(coder: NSCoder) { nil }

    override func refresh() {
        let hide = compact || c.own(name, "hide_empty") as? Bool ?? false
        shown = Store.shared.workspaces.filter { !hide || $0.windows > 0 || $0.focused }
        var at = edge("padding_outer", "start"); cells = []
        for (i, w) in shown.enumerated() {
            let s = state(w), high = number(c.style(name, "height", s)) ?? height, wide = number(c.style(name, "width", s)) ?? height
            if i > 0 { at += Config.space(c.own(name, "gap"), i - 1) }
            let across = (look.thickness - high) / 2
            cells.append(look.vertical ? NSRect(x: across, y: at, width: high, height: wide) : NSRect(x: at, y: across, width: wide, height: high)); at += wide
        }
        total = shown.isEmpty ? 0 : at + edge("padding_outer", "end")
        numbers.needsDisplay = true; move(animated: placed)
    }
    override func layout() { super.layout(); numbers.frame = bounds; move(animated: false) }
    private func shape(_ r: NSRect, _ s: String) -> (NSRect, CGFloat) {
        if style == "dots" {
            let d = min(r.width, r.height) * (s == "focused" ? 0.36 : s == "occupied" ? 0.3 : 0.2), long = s == "focused" ? (look.vertical ? r.height : r.width) * 0.76 : d
            return (look.vertical ? NSRect(x: r.midX - d / 2, y: r.midY - long / 2, width: d, height: long) : NSRect(x: r.midX - long / 2, y: r.midY - d / 2, width: long, height: d), d / 2)
        }
        return (r, min(c.snum(name, "radius", s), min(r.width, r.height) / 2))
    }
    private func move(animated: Bool) {
        guard let i = shown.firstIndex(where: \.focused), cells.indices.contains(i) else { pill.isHidden = true; return }
        let animated = animated && c.own(name, "sliding") as? Bool ?? true
        CATransaction.begin(); CATransaction.setDisableActions(!animated); CATransaction.setAnimationDuration(Double(c.num("bar", "animation")))
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))
        let (r, radius) = shape(cells[i], "focused")
        pill.isHidden = false; pill.cornerRadius = radius; pill.frame = r; CATransaction.commit(); placed = true
    }
    private func paint() {
        let labels = c.own(name, "labels") as? [Any] ?? [], on = c.own(name, "label_on") as? String ?? "all", rule = look.theme.color(c.own(name, "separator") as? String ?? "none")
        if rule.alphaComponent > 0 { rule.setFill(); for i in cells.indices.dropFirst() { let a = cells[i - 1], b = cells[i], long = height * 0.45; (look.vertical ? NSRect(x: a.midX - long / 2, y: (a.maxY + b.minY) / 2 - 0.5, width: long, height: 1) : NSRect(x: (a.maxX + b.minX) / 2 - 0.5, y: a.midY - long / 2, width: 1, height: long)).fill() } }
        for (i, w) in shown.enumerated() where cells.indices.contains(i) {
            let s = state(w), (r, radius) = shape(cells[i], s)
            if style == "dots" { if !w.focused { color("foreground", s).setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }; continue }
            if !w.focused {
                let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
                look.theme.color(c.sstr(name, "background", s), c.snum(name, "background_opacity", s)).setFill(); path.fill()
                let edge = color("border", s); if edge.alphaComponent > 0 { edge.setStroke(); path.lineWidth = c.snum(name, "border_width", s); path.stroke() }
            }
            if on == "none" || on == "in use" && s == "empty" { continue }
            let label = labels.indices.contains(w.number - 1) ? labels[w.number - 1] as? String ?? w.name : w.name
            let t = NSAttributedString(string: label, attributes: [.font: c.font(name, state: s), .foregroundColor: color("foreground", s)]), z = t.size()
            t.draw(at: NSPoint(x: r.midX - z.width / 2 + (look.vertical ? offset : 0), y: r.midY - z.height / 2 + (look.vertical ? 0 : offset)))
        }
    }
    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil), at = look.vertical ? p.y : p.x
        let near = cells.enumerated().min { abs((look.vertical ? $0.1.midY : $0.1.midX) - at) < abs((look.vertical ? $1.1.midY : $1.1.midX) - at) }
        if let i = near?.offset { fire("workspace.\(shown[i].number)") }
    }
}

/// Other apps' menu bar icons.
final class TrayWidget: Widget {
    private var items: [TrayItem] = []
    private var picture: CGFloat { look.config.own(name, "icon_size") as? Double ?? 16 }
    private var cell: CGFloat { picture + (look.config.own(name, "gap") as? Double ?? 10) }
    override var hovers: Bool { false }
    override var length: CGFloat { TraySource.shared.allowed ? CGFloat(items.count) * cell : cell }
    override func refresh() {
        let hidden = look.config.own(name, "hide") as? [Any] ?? []
        items = Store.shared.tray.filter { i in !hidden.contains { ($0 as? String).map { i.bundle == $0 || i.name == $0 } ?? false } }
        removeAllToolTips(); for (n, i) in items.enumerated() { addToolTip(rect(n), owner: i.name as NSString, userData: nil) }
        needsDisplay = true
    }
    func rect(_ n: Int) -> NSRect { look.vertical ? NSRect(x: 0, y: CGFloat(n) * cell, width: bounds.width, height: cell) : NSRect(x: CGFloat(n) * cell, y: 0, width: cell, height: bounds.height) }
    override func draw(_: NSRect) {
        func put(_ i: NSImage, _ r: NSRect) {
            i.draw(in: NSRect(x: r.midX - i.size.width / 2, y: r.midY - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if !TraySource.shared.allowed { Icons.image("lock.fill", size: 12, color: color("foreground")).map { put($0, bounds) }; return }
        let mono = look.config.own(name, "monochrome") as? Bool ?? true
        for (n, i) in items.enumerated() {
            let chosen = look.config.root.get(["widget", name, "icons", i.name]) as? String
            if let s = chosen, let g = Icons.image(s, size: picture * 0.82, color: color("foreground"), solid: true) { put(g, rect(n)); continue }
            if let g = i.glyph { let f = Icons.fit(g, height: picture, width: picture * 1.4); put(mono ? Icons.tinted(f, color("foreground")) : f, rect(n)) }
            else { put(Icons.letter(i.name, size: picture, color: color("foreground")), rect(n)) }
        }
    }
    override func mouseUp(with e: NSEvent) {
        guard TraySource.shared.allowed else { TraySource.shared.ask(); return }
        let p = convert(e.locationInWindow, from: nil), n = Int((look.vertical ? p.y : p.x) / cell)
        if items.indices.contains(n) { AppDelegate.shared.panels.tray(items[n], from: self, rect: rect(n)) }
    }
    override func rightMouseDown(with e: NSEvent) { mouseUp(with: e) }
    func open(_ name: String) { if let n = items.firstIndex(where: { $0.name == name }) { AppDelegate.shared.panels.tray(items[n], from: self, rect: rect(n)) } }
}
