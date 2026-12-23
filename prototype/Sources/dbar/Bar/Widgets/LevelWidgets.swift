import Foundation

enum VolumeKind: WidgetKind {
    static let name = "volume", needs: [Source] = [SoundSource.output]
    static let clicks = ["click": "panel.volume", "scroll_up": "volume.up", "scroll_down": "volume.down"]
    static let menu = ["volume.mute"]

    static func content(_ style: Style) -> WidgetContent? {
        let sound = SoundSource.output
        guard let level = sound.level else { return WidgetContent(icon: "speaker.wave.3.fill", hint: "This output sets its own volume") }
        let percent = Int((level * 100).rounded())
        let silent = sound.muted || percent == 0
        return WidgetContent(
            icon: silent ? "speaker.slash.fill" : "speaker.wave.3.fill", text: "\(percent)\(style.vertical ? "" : "%")", fill: Double(level),
            value: sound.muted ? -percent : percent)
    }
}

enum BrightnessKind: WidgetKind {
    static let name = "brightness", needs: [Source] = [BrightnessSource.shared]
    static let clicks = ["click": "panel.brightness", "scroll_up": "brightness.up", "scroll_down": "brightness.down"]

    static func content(_ style: Style) -> WidgetContent? {
        guard let level = BrightnessSource.shared.level else { return nil }
        let percent = Int((level * 100).rounded())
        return WidgetContent(icon: percent < 35 ? "sun.min.fill" : "sun.max.fill", text: "\(percent)\(style.vertical ? "" : "%")", value: percent)
    }
}
