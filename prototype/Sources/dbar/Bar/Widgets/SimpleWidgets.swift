import AppKit

enum ControlKind: WidgetKind {
    static let name = "control", clicks = ["click": "panel.control"]
    static func content(_: Style) -> WidgetContent? { WidgetContent(icon: "switch.2") }
}

/// A bell with the number of notifications not looked at yet.
enum NotificationsKind: WidgetKind {
    static let name = "notifications", needs: [Source] = [NoteSource.shared],
        clicks = ["click": "panel.control.notifications"], menu = ["notifications.quiet"]
    static func content(_ style: Style) -> WidgetContent? {
        let now = NoteSource.shared
        if now.unread == 0, !now.quiet, style.option("hide_when", "never") == "empty" { return nil }
        return WidgetContent(
            icon: now.quiet ? "bell.slash" : now.unread > 0 ? "bell.fill" : "bell", text: now.unread > 0 && style.option("count", true) ? "\(now.unread)" : "",
            hint: now.quiet ? "Do not disturb" : now.unread == 0 ? "Nothing new" : "\(now.unread) new")
    }
}

/// The files that wait at the notch, for a bar that is somewhere else.
enum ShelfKind: WidgetKind {
    static let name = "shelf", needs: [Source] = [HeldFiles.shared], clicks = ["click": "panel.shelf"]
    static func content(_ style: Style) -> WidgetContent? {
        let count = HeldFiles.shared.paths.count
        if count == 0, style.option("hide_when", "empty") == "empty" { return nil }
        return WidgetContent(
            icon: count > 0 ? "tray.full" : "tray", text: count > 0 ? "\(count)" : "", hint: count == 1 ? "One file is waiting" : "\(count) files are waiting")
    }
}

enum SessionKind: WidgetKind {
    static let name = "session", clicks = ["click": "panel.session"]
    static func content(_: Style) -> WidgetContent? { WidgetContent(icon: "power", hint: "Lock, sleep, restart, shut down") }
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
        guard let feed = FeedSource.shared.feeds[style.name] else { return nil }
        if style.vertical, let wave = feed.wave { return WidgetContent(color: feed.color, hint: feed.text.isEmpty ? nil : feed.text, wave: wave) }
        guard !(feed.text.isEmpty && feed.icon == nil) else { return nil }
        let hasIcon = (feed.icon ?? style.option("icon") as String?) != nil
        var content = WidgetContent(
            icon: feed.icon, text: style.vertical && hasIcon && feed.text.count > 4 ? "" : feed.text, color: feed.color, seconds: feed.seconds)
        switch feed.icon {  // two that are more than a symbol
        case "wave": content.wave = feed.wave ?? false
        case "cover":
            content.icon = "music.note"
            content.image = MusicSource.shared.song?.art.map { Icons.rounded($0, size: style.number("icon_size") + 3, radius: 4) }
        default: break
        }
        return content
    }
}

enum ExtensionKind: WidgetKind {
    static let name = "extension", needs = FeedKind.needs, clicks = FeedKind.clicks, stretches = true
    static func content(_ style: Style) -> WidgetContent? { FeedKind.content(style) }
}

/// A mistake in the settings file. The bar adds this by itself.
enum ProblemKind: WidgetKind {
    static let name = "error", clicks = ["click": "bar.config"], menu = ["bar.config"], stretches = true
    static var problem = ""
    static func content(_ style: Style) -> WidgetContent? {
        return WidgetContent(icon: "exclamationmark.triangle.fill", text: style.vertical ? "" : problem, color: "error", hint: problem)
    }
}

/// A name in the settings that belongs to no widget.
enum UnknownKind: WidgetKind {
    static let name = "unknown"
    static func content(_ style: Style) -> WidgetContent? {
        WidgetContent(
            icon: "questionmark.square.dashed", text: style.vertical ? "" : style.name, color: "error", hint: "There is no widget called “\(style.name)”")
    }
}
