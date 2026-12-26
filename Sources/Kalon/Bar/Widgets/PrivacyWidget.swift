import AppKit

/// The microphone and camera, shown while something uses them.
enum PrivacyKind: WidgetKind {
    static let name = "privacy", needs: [Source] = [PrivacySource.shared], clicks = ["click": "panel.microphone"]

    static func apps(listening: [String], watching: [String], recording: [String], watch: String, screen: Bool) -> [String] {
        ((watch != "camera" ? listening : []) + (watch != "microphone" ? watching : []) + (screen ? recording : [])).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    }

    static func content(_ style: Style) -> WidgetContent? {
        let now = PrivacySource.shared
        let watch = style.option("watch", "both")
        let hidesIdle = style.option("hide_idle", true)
        let sensors: [(icon: String, on: Bool, wanted: Bool, says: String)] = [
            ("mic.fill", !now.listening.isEmpty, watch != "camera", "Microphone: " + now.listening.joined(separator: ", ")),
            ("video.fill", now.camera, watch != "microphone", "Camera: " + (now.watching.isEmpty ? "in use" : now.watching.joined(separator: ", "))),
            ("rectangle.inset.filled.and.person.filled", !now.recording.isEmpty, style.option("screen", false), "Screen: " + now.recording.joined(separator: ", ")),
        ]
        let shown = sensors.filter { $0.wanted && ($0.on || !hidesIdle) }
        let active = shown.filter(\.on)
        guard !shown.isEmpty else { return nil }

        let icons = shown.compactMap {
            Icons.image(
                $0.icon, size: style.number("icon_size"),
                color: style.paint($0.on ? style.option("active_color", "error") : style.option("idle_color", "on_surface_variant/0.5")), solid: true)
        }
        let apps = apps(listening: now.listening, watching: now.watching, recording: now.recording, watch: watch, screen: style.option("screen", false))
        return WidgetContent(
            image: Icons.row(icons, gap: style.option("gap", 5.0), vertical: style.vertical),
            text: style.vertical || !style.option("show_app", false) ? "" : apps.joined(separator: ", "),
            hint: active.isEmpty ? "Microphone and camera are off" : active.map(\.says).joined(separator: "\n"))
    }
}
