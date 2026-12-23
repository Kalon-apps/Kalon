import AppKit

/// An icon and some text. On a vertical bar the icon sits above the text.
final class ContentWidget: Widget {
    private var icon: NSImage?, text = NSAttributedString(), textSize = NSSize.zero
    private var lastValue: Int?, reveal: Timer?
    private var seconds: Double?, wave: (dances: Bool, color: NSColor)?
    private var gliding: GlideLayer?, dancing: WaveLayer?

    override var length: CGFloat {
        guard icon != nil || text.length > 0 else { return 0 }
        let least = style.number("min_width")
        let icon = icon?.size ?? .zero
        if style.vertical { return max(least, icon.height + gap + textSize.height + padding).rounded(.up) }
        let most = style.option("max_width", kind.stretches ? 260.0 : 600.0)
        return min(max(least, icon.width + gap + textSize.width + padding).rounded(.up), most, limit ?? .infinity)
    }
    private var padding: CGFloat { style.edge("padding", "start") + style.edge("padding", "end") }
    private var gap: CGFloat { icon != nil && text.length > 0 ? (style.vertical ? 2 : style.number("icon_gap")) : 0 }

    override var spoken: String {
        kind.content(style).map { content in content.hint ?? [content.text, content.detail].filter { !$0.isEmpty }.joined(separator: ", ") } ?? ""
    }
    override func refresh() {
        icon = nil
        text = NSAttributedString()
        seconds = nil
        wave = nil
        defer {
            needsDisplay = true
            needsLayout = true
            textSize = measure()
        }
        guard let content = kind.content(style) else { return }
        let tint = content.color.map(style.paint) ?? style.color("foreground")
        var words = visibleText(content)
        seconds = Motion.still ? nil : content.seconds
        if let dances = content.wave, style.vertical || (style.option("show_icon", true) && style.option("icon") as String? == nil) {
            wave = (dances, tint)
            icon = NSImage(size: waveShape.size)  // keeps the place free
        }

        if style.option("show_icon", true), wave == nil {
            let own = style.option("icon") as String?
            if own == nil, let image = content.image {
                icon = image
            } else if let name = own ?? content.icon, name != "none" {
                let color = content.color == nil && style.config.style(self.name, "icon_color") != nil ? style.color("icon_color") : tint
                icon = Icons.image(name, size: style.number("icon_size"), color: color, level: content.fill)
                if icon == nil { words = [name, words].filter { !$0.isEmpty }.joined(separator: " ") }  // not a symbol, so a letter or an emoji
            }
        }
        if let label = style.option("label") as String?, !label.isEmpty, !style.vertical, !words.isEmpty || textMode == "always" {
            words = [label, words].filter { !$0.isEmpty }.joined(separator: " ")
        }
        text = attributed(words, content, tint)
        toolTip = style.flag("tooltip") ? content.hint : nil
    }

    // MARK: when the text shows
    /// "always", "hover", "never", or "changing": volume and brightness show their number only while it changes.
    private var textMode: String { style.option("text", true) ? style.option("text", "always") : "never" }
    override func pointedChanged() { if textMode == "hover" { refreshAndPlace() } }
    private func refreshAndPlace() {
        refresh()
        (window?.contentView as? Bar)?.place(animated: true)
    }

    private func visibleText(_ content: WidgetContent) -> String {
        switch textMode {
        case "never": return ""
        case "hover": return pointed ? content.text : ""
        case "changing":
            guard let value = content.value else { return content.text }
            if let last = lastValue, last != value {
                reveal?.invalidate()
                reveal = .scheduledTimer(withTimeInterval: 1.4, repeats: false) { [weak self] _ in
                    self?.reveal = nil
                    self?.refreshAndPlace()
                }
            }
            lastValue = value
            return reveal == nil ? "" : content.text
        default: return content.text
        }
    }
    private func attributed(_ words: String, _ content: WidgetContent, _ tint: NSColor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = style.vertical ? .byClipping : .byTruncatingTail
        if style.vertical { paragraph.alignment = .center }
        let main: [NSAttributedString.Key: Any] = [
            .font: style.config.font(name, scale: style.vertical && kind.name != "clock" ? 0.78 : 1), .foregroundColor: tint, .paragraphStyle: paragraph,
        ]
        let line = NSMutableAttributedString(string: words, attributes: main)
        guard !content.detail.isEmpty, !words.isEmpty else { return line }
        let quiet = main.merging([.foregroundColor: style.color("detail"), .font: style.config.font(name, prefix: "detail_")]) { $1 }
        content.detailFirst
            ? line.insert(NSAttributedString(string: content.detail + "  ", attributes: quiet), at: 0)
            : line.append(NSAttributedString(string: "  " + content.detail, attributes: quiet))
        return line
    }

    // MARK: drawing
    private func measure() -> NSSize {
        text.length == 0 ? .zero : text.boundingRect(with: NSSize(width: 2000, height: 2000), options: .usesLineFragmentOrigin).size
    }

    // MARK: moving parts
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // By the width it is going to have, so that a bar that is still making room does not begin it again and again.
        let (left, room) = room(in: length)
        let iconWidth = icon?.size.width ?? 0
        let iconLast = style.config.style(name, "icon_side") as? String == "after" && textSize.width > 0
        let middle = bounds.midY + (style.vertical ? 0 : style.number("offset"))
        if let wave {
            if dancing?.dances != wave.dances || dancing?.color != wave.color {
                swap(&dancing, for: WaveLayer(wave.color, dances: wave.dances, shape: waveShape))
            }
            let start = iconLast ? left + min(textSize.width, room) + gap : left
            dancing?.position = CGPoint(x: style.vertical ? bounds.midX : start + iconWidth / 2, y: middle)
        } else {
            swap(&dancing, for: nil)
        }
        guard let seconds, !style.vertical, room > 20, textSize.width > room + 1 else {
            swap(&gliding, for: nil)
            return
        }
        let beside = icon == nil ? GlideLayer.soft : min(GlideLayer.soft, gap / 2)  // half of the space to the picture stays empty
        let fade = iconLast ? (left: GlideLayer.soft, right: beside) : (left: beside, right: GlideLayer.soft)
        if gliding == nil || gliding?.text != text || gliding?.room != room || gliding?.seconds != seconds {  // a line sung twice begins again
            swap(&gliding, for: GlideLayer(text, size: textSize, room: room, fade: fade, seconds: seconds, scale: window?.backingScaleFactor ?? 2))
        }
        gliding?.position = CGPoint(x: left + (iconLast ? 0 : iconWidth + gap) + (room + fade.right - fade.left) / 2, y: middle)
    }
    private var waveShape: WaveLayer.Shape { style.vertical ? .large : .small }
    private func swap<Part: CALayer>(_ old: inout Part?, for new: Part?) {
        guard old != nil || new != nil else { return }
        old?.removeFromSuperlayer()
        old = new
        if let new { layer?.addSublayer(new) }
        needsDisplay = true
    }

    override func draw(_: NSRect) {
        let nudge = NSAffineTransform()
        let offset = style.number("offset")
        nudge.translateX(by: style.vertical ? offset : 0, yBy: style.vertical ? 0 : offset)
        nudge.concat()
        style.vertical ? drawStacked() : drawInLine()
    }
    private func drawStacked() {
        let size = icon?.size ?? .zero
        let top = (bounds.height - size.height - gap - textSize.height) / 2
        icon?.draw(upright: NSRect(origin: NSPoint(x: (bounds.width - size.width) / 2, y: top), size: size))
        text.draw(with: NSRect(x: 0, y: top + size.height + gap, width: bounds.width, height: textSize.height + 1), options: .usesLineFragmentOrigin)
    }
    private func room(in width: CGFloat) -> (left: CGFloat, text: CGFloat) {
        let size = icon?.size ?? .zero
        let start = style.edge("padding", "start")
        let end = style.edge("padding", "end")
        let left = start + max(0, (width - start - end - size.width - gap - textSize.width) / 2)  // centred when min_width leaves room
        return (left, max(0, width - left - size.width - gap - end + 1))
    }
    private func drawInLine() {
        let size = icon?.size ?? .zero
        let (left, room) = room(in: bounds.width)
        let iconLast = style.config.style(name, "icon_side") as? String == "after" && textSize.width > 0
        icon?.draw(
            upright: NSRect(origin: NSPoint(x: iconLast ? left + min(textSize.width, room) + gap : left, y: (bounds.height - size.height) / 2), size: size))
        if gliding != nil { return }
        text.draw(
            with: NSRect(x: iconLast ? left : left + size.width + gap, y: (bounds.height - textSize.height) / 2, width: room, height: textSize.height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

extension NSImage {
    /// The bar's views count from the top; pictures should still stand upright in them.
    func draw(upright box: NSRect) { draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
}
