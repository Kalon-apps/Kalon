import AppKit

enum ControlKind: WidgetKind {
    static let name = "control", clicks = ["click": "panel.control"]
    static func content(_: Style) -> WidgetContent? { WidgetContent(icon: "switch.2") }
}

enum TextKind: WidgetKind {
    static let name = "text"
    static func content(_ style: Style) -> WidgetContent? { WidgetContent(text: style.option("content", "Text")) }
}

/// Empty space of a chosen width.
enum SpacerKind: WidgetKind {
    static let name = "spacer"
    static func view(_ style: Style) -> Widget { SpacerWidget(style, self) }
    private final class SpacerWidget: Widget {
        override var hovers: Bool { false }
        override var length: CGFloat { style.option("width", 16.0) }
    }
}

/// A person's own command, or something another program pushes.
enum FeedKind: WidgetKind {
    static let name = "script", needs: [Source] = [FeedSource.shared], clicks = ["click": "panel.script"]

    static func content(_ style: Style) -> WidgetContent? {
        guard let feed = FeedSource.shared.feeds[style.name], !(feed.text.isEmpty && feed.icon == nil) else { return nil }
        let hasIcon = (feed.icon ?? style.option("icon") as String?) != nil
        return WidgetContent(icon: feed.icon, text: style.vertical && hasIcon && feed.text.count > 4 ? "" : feed.text, color: feed.color)
    }
}

enum ExtensionKind: WidgetKind {
    static let name = "extension", needs = FeedKind.needs, clicks = FeedKind.clicks
    static func content(_ style: Style) -> WidgetContent? { FeedKind.content(style) }
}

/// A mistake in the settings file. The bar adds this by itself.
enum ProblemKind: WidgetKind {
    static let name = "error", clicks = ["click": "bar.config"]
    static func content(_ style: Style) -> WidgetContent? {
        let problem = BarApp.shared.problem ?? ""
        return WidgetContent(icon: "exclamationmark.triangle.fill", text: style.vertical ? "" : problem, color: "error", hint: problem)
    }
}

/// A name in the settings that belongs to no widget.
enum UnknownKind: WidgetKind {
    static let name = "unknown"
    static func content(_ style: Style) -> WidgetContent? { WidgetContent(icon: "questionmark.square.dashed", text: style.vertical ? "" : style.name, color: "error", hint: "There is no widget called “\(style.name)”") }
}
