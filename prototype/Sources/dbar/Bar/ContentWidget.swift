import AppKit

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
