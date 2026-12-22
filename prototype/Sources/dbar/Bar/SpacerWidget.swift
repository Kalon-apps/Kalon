import AppKit

/// Empty space of a chosen width.
final class SpacerWidget: Widget {
    override var hovers: Bool { false }
    override var length: CGFloat { CGFloat(look.config.own(name, "width") as? Double ?? 16) }
}
