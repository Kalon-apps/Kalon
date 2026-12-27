import AppKit

enum Icons {
    /// An SF Symbol by name, the drawn Bluetooth mark, or nil when the name is really a text glyph.
    static func image(_ name: String, size: CGFloat, color: NSColor, level: Double = 1, solid: Bool = false) -> NSImage? {
        if name == "bluetooth" { return bluetooth(size, color) }
        let c = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(solid ? .init(paletteColors: [color]) : .init(hierarchicalColor: color))
        return NSImage(systemSymbolName: name, variableValue: level, accessibilityDescription: nil)?.withSymbolConfiguration(c)
    }
    /// One of several symbols that take turns, always in a picture of the same size. They keep to the left and to the same middle line,
    /// so what they have in common, such as the speaker, stays where it is.
    static func steady(_ name: String, among all: [String], size: CGFloat, color: NSColor, level: Double = 1) -> NSImage? {
        guard let icon = image(name, size: size, color: color, level: level) else { return nil }
        let group = all.compactMap { image($0, size: size, color: color) }
        guard group.count > 1 else { return icon }
        let half = group.map { max($0.alignmentRect.midY, $0.size.height - $0.alignmentRect.midY) }.max()!.rounded(.up)
        let wide = group.map(\.size.width).max()!
        return NSImage(size: NSSize(width: wide, height: half * 2), flipped: false) { _ in
            icon.draw(at: NSPoint(x: 0, y: half - icon.alignmentRect.midY), from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
    }
    static func bluetooth(_ size: CGFloat, _ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: size * 0.8, height: size * 1.15), flipped: false) { r in
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: r.width * x, y: r.height * y) }
            let b = NSBezierPath()
            b.move(to: p(0.12, 0.28))
            b.line(to: p(0.85, 0.72))
            b.line(to: p(0.5, 0.95))
            b.line(to: p(0.5, 0.05))
            b.line(to: p(0.85, 0.28))
            b.line(to: p(0.12, 0.72))
            b.lineWidth = max(1.2, size / 9)
            b.lineJoinStyle = .round
            b.lineCapStyle = .round
            color.setStroke()
            b.stroke()
            return true
        }
    }
    static func tinted(_ i: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: i.size, flipped: false) { r in
            i.draw(in: r)
            color.set()
            r.fill(using: .sourceIn)
            return true
        }
    }
    /// A picture in many colours as a single-colour shape. A mark on a filled background is cut out of it, so it stays readable.
    static func shape(_ image: NSImage) -> NSImage {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let pixels = Pixels(picture) else { return image }
        return pixels.shape().map { NSImage(cgImage: $0, size: image.size) } ?? image
    }
    static func fit(_ i: NSImage, height: CGFloat, width: CGFloat) -> NSImage {
        let k = min(height / i.size.height, width / i.size.width)
        let c = i.copy() as! NSImage
        c.size = NSSize(width: i.size.width * k, height: i.size.height * k)
        return c
    }
    static func words(_ text: String, font: NSFont, color: NSColor) -> NSImage {
        let words = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let size = words.size()
        return NSImage(size: NSSize(width: ceil(size.width), height: ceil(size.height)), flipped: false) {
            words.draw(in: $0)
            return true
        }
    }
    /// Last resort for an app with no readable icon: its first letter in a thin rounded square.
    static func letter(_ name: String, size: CGFloat, color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let b = NSBezierPath(roundedRect: r.insetBy(dx: 0.8, dy: 0.8), xRadius: 4.5, yRadius: 4.5)
            b.lineWidth = 1.3
            color.setStroke()
            b.stroke()
            let t = NSAttributedString(
                string: String(name.prefix(1)).uppercased(),
                attributes: [.font: NSFont.systemFont(ofSize: size * 0.58, weight: .bold), .foregroundColor: color])
            let s = t.size()
            t.draw(at: NSPoint(x: r.midX - s.width / 2, y: r.midY - s.height / 2))
            return true
        }
    }
    /// An icon with a number at its upper right, or a dot without one. The icon gives way a little around it, so that both stay readable.
    static func badged(_ icon: NSImage, _ text: String?, size: CGFloat, ground: NSColor, ink: NSColor) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: size * 0.54, weight: .bold)
        let words = NSAttributedString(string: text ?? "", attributes: [.font: font, .foregroundColor: ink])
        let high = text == nil ? size * 0.42 : size * 0.64
        let wide = text == nil ? high : max(high, ceil(words.size().width) + size * 0.28)
        // A number covers only the corner and stands out on the right, so the icon stays known; a dot sits on the corner.
        let start = text == nil ? icon.size.width - high * 0.7 : icon.size.width * 0.64
        let over = size * 0.16
        let whole = NSSize(width: max(icon.size.width, ceil(start + wide)), height: icon.size.height + 2 * over)
        return NSImage(size: whole, flipped: false) { _ in
            let pill = NSRect(x: start, y: whole.height - high, width: wide, height: high)
            func shape(_ grown: CGFloat) -> NSBezierPath {
                let box = pill.insetBy(dx: -grown, dy: -grown)
                return NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2)
            }
            icon.draw(in: NSRect(origin: NSPoint(x: 0, y: over), size: icon.size))
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSColor.black.setFill()
            shape(size * 0.08).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            ground.setFill()
            shape(0).fill()
            let middle = pill.midY - (font.ascender + font.descender) / 2 + font.descender
            words.draw(at: NSPoint(x: pill.midX - words.size().width / 2, y: middle))
            return true
        }
    }
    /// Twelve points high at the usual icon size of 13.
    static func battery(_ percent: Int, charging: Bool, size: CGFloat = 13, color: NSColor) -> NSImage {
        let scale = size / 13
        return NSImage(size: NSSize(width: 25 * scale, height: 12 * scale), flipped: false) { _ in
            let r = NSRect(x: 0, y: 0, width: 25, height: 12)
            NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)
            let body = NSRect(x: 0.6, y: 0.6, width: 21.8, height: 10.8)
            let shell = NSBezierPath(roundedRect: body, xRadius: 3.6, yRadius: 3.6)
            color.withAlphaComponent(0.45).set()
            shell.lineWidth = 1.1
            shell.stroke()
            NSBezierPath(roundedRect: NSRect(x: 23.4, y: 4, width: 1.5, height: 4), xRadius: 0.75, yRadius: 0.75).fill()
            color.set()
            let full = body.insetBy(dx: 1.8, dy: 1.8)
            NSBezierPath(
                roundedRect: NSRect(x: full.minX, y: full.minY, width: max(2.5, full.width * CGFloat(percent) / 100), height: full.height), xRadius: 2,
                yRadius: 2
            ).fill()
            if charging, let bolt = Icons.image("bolt.fill", size: 9.5, color: color), let g = NSGraphicsContext.current {
                let b = NSRect(x: body.midX - bolt.size.width / 2, y: r.midY - bolt.size.height / 2, width: bolt.size.width, height: bolt.size.height)
                g.compositingOperation = .destinationOut
                bolt.draw(in: b.insetBy(dx: -1.6, dy: -1.6), from: .zero, operation: .destinationOut, fraction: 1)
                bolt.draw(in: b, from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
    }

    static func rounded(_ image: NSImage, size: Double, radius: Double) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { box in
            NSBezierPath(roundedRect: box, xRadius: min(radius, size / 2), yRadius: min(radius, size / 2)).addClip()
            image.draw(in: box)
            return true
        }
    }
    /// Several icons side by side, or stacked on a vertical bar.
    static func row(_ icons: [NSImage], gap: CGFloat, vertical: Bool) -> NSImage {
        let widths = icons.map(\.size.width)
        let heights = icons.map(\.size.height)
        let gaps = gap * CGFloat(max(0, icons.count - 1))
        let size =
            vertical ? NSSize(width: widths.max() ?? 0, height: heights.reduce(gaps, +)) : NSSize(width: widths.reduce(gaps, +), height: heights.max() ?? 0)
        return NSImage(size: size, flipped: false) { box in
            var at: CGFloat = 0
            for icon in icons {
                let origin =
                    vertical
                    ? NSPoint(x: (box.width - icon.size.width) / 2, y: box.height - at - icon.size.height)
                    : NSPoint(x: at, y: (box.height - icon.size.height) / 2)
                icon.draw(in: NSRect(origin: origin, size: icon.size))
                at += (vertical ? icon.size.height : icon.size.width) + gap
            }
            return true
        }
    }
}
