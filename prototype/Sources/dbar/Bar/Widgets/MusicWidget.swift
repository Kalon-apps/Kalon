import AppKit

enum MusicKind: WidgetKind {
    static let name = "music", needs: [Source] = [MusicSource.shared], stretches = true
    static let clicks = [
        "click": "panel.music", "middle_click": "music.toggle", "scroll_up": "volume.up", "scroll_down": "volume.down",
    ]
    static let menu = ["music.next"]

    static func content(_ style: Style) -> WidgetContent? {
        guard let song = MusicSource.shared.song, song.playing || style.option("hide_when", "never") != "paused" else { return nil }
        let artist = style.option("artist", "after")
        var content = WidgetContent(
            icon: song.playing ? "waveform" : "pause.fill", text: style.vertical ? "" : song.title, color: song.playing ? nil : "on_surface_variant")
        content.detail = artist == "hidden" ? "" : song.artist
        content.detailFirst = artist == "before"
        content.hint = [song.title, song.artist].filter { !$0.isEmpty }.joined(separator: "\n")
        if song.playing, style.option("art", true), let art = song.art {
            content.image = Icons.rounded(art, size: style.option("art_size", 18.0), radius: style.option("art_radius", 4.5))
        }
        return content
    }
}

enum ActiveAppKind: WidgetKind {
    static let name = "app", needs: [Source] = [ActiveAppSource.shared], stretches = true

    static func content(_ style: Style) -> WidgetContent? {
        guard let app = ActiveAppSource.shared.app else { return nil }
        return WidgetContent(image: app.icon.map { Icons.rounded($0, size: 16, radius: 0) }, text: style.vertical ? "" : app.localizedName ?? "")
    }
}
