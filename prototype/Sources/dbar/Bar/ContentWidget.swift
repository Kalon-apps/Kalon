import AppKit

/// An icon and some text. On a vertical bar the icon sits above the text.
final class ContentWidget: Widget {
    private var icon: NSImage?, text = NSAttributedString(), textSize = NSSize.zero
    private var lastValue: Int?, reveal: Timer?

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
        defer {
            needsDisplay = true
            textSize = measure()
        }
        guard let content = kind.content(style) else { return }
        let tint = content.color.map(style.paint) ?? style.color("foreground")
        var words = visibleText(content)

        if style.option("show_icon", true) {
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
    private func drawInLine() {
        let size = icon?.size ?? .zero
        let start = style.edge("padding", "start")
        let end = style.edge("padding", "end")
        let left = start + max(0, (bounds.width - start - end - size.width - gap - textSize.width) / 2)  // centred when min_width leaves room
        let room = max(0, bounds.width - left - size.width - gap - end + 1)
        let iconLast = style.config.style(name, "icon_side") as? String == "after" && textSize.width > 0
        icon?.draw(
            upright: NSRect(origin: NSPoint(x: iconLast ? left + min(textSize.width, room) + gap : left, y: (bounds.height - size.height) / 2), size: size))
        text.draw(
            with: NSRect(x: iconLast ? left : left + size.width + gap, y: (bounds.height - textSize.height) / 2, width: room, height: textSize.height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

extension NSImage {
    /// The bar's views count from the top; pictures should still stand upright in them.
    func draw(upright box: NSRect) { draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
}
