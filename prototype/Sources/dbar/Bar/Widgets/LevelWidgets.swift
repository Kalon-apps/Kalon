import Foundation

enum VolumeKind: WidgetKind {
    static let name = "volume", needs: [Source] = [SoundSource.output]
    static let clicks = ["click": "panel.volume", "scroll_up": "volume.up", "scroll_down": "volume.down"]
    static let menu = ["volume.mute"]

    static let icons = ["speaker.wave.3.fill", "speaker.slash.fill"]

    static func content(_ style: Style) -> WidgetContent? {
        let sound = SoundSource.output
        guard let level = sound.level else { return WidgetContent(icon: icons[0], hint: "This output sets its own volume") }
        return content(level: level, muted: sound.muted, style)
    }
    static func content(level: Float, muted: Bool, _ style: Style) -> WidgetContent {
        let percent = Int((level * 100).rounded()), sign = style.vertical ? "" : "%"
        return WidgetContent(
            icon: icons[muted || percent == 0 ? 1 : 0], icons: icons, text: "\(percent)\(sign)", widest: "100" + sign, fill: Double(level))
    }
}

enum BrightnessKind: WidgetKind {
    static let name = "brightness", needs: [Source] = [BrightnessSource.shared]
    static let clicks = ["click": "panel.brightness", "scroll_up": "brightness.up", "scroll_down": "brightness.down"]

    static func content(_ style: Style) -> WidgetContent? {
        guard let level = BrightnessSource.shared.level else { return nil }
        let sign = style.vertical ? "" : "%"
        return WidgetContent(icon: "sun.max.fill", text: "\(Int((level * 100).rounded()))\(sign)", widest: "100" + sign)
    }
}
