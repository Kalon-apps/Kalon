import AppKit

/// The microphone and camera, shown while something uses them.
enum PrivacyKind: WidgetKind {
    static let name = "privacy", needs: [Source] = [PrivacySource.shared], clicks = ["click": "panel.microphone"]

    static func content(_ style: Style) -> WidgetContent? {
        let now = PrivacySource.shared, watch = style.option("watch", "both")
        let microphone = !now.listening.isEmpty && watch != "camera", camera = now.camera && watch != "microphone", hidesIdle = style.option("hide_idle", true)
        guard microphone || camera || !hidesIdle else { return nil }

        func icon(_ name: String, on: Bool) -> NSImage? {
            guard on || !hidesIdle else { return nil }
            return Icons.image(name, size: style.number("icon_size"), color: style.paint(on ? style.option("active_color", "error") : style.option("idle_color", "on_surface_variant/0.5")), solid: true)
        }
        let icons = [watch == "camera" ? nil : icon("mic.fill", on: microphone), watch == "microphone" ? nil : icon("video.fill", on: camera)].compactMap { $0 }
        let apps = now.listening.joined(separator: ", ")
        let hint = [microphone ? "Microphone: \(apps)" : nil, camera ? "Camera is on" : nil].compactMap { $0 }.joined(separator: "\n")
        return WidgetContent(image: Icons.row(icons, gap: style.option("gap", 5.0), vertical: style.vertical),
                       text: microphone && !style.vertical && style.option("show_app", false) ? apps : "", hint: hint.isEmpty ? "Microphone and camera are off" : hint)
    }
}
