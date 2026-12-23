import Foundation

/// What each way of mixing would make of a wallpaper.
final class MixPreviews: ObservableObject {
    @Published private(set) var colors: [String: Data] = [:]
    private var shown = "", waiting: [String] = []

    func show(_ picture: URL?, _ config: Config) {
        let mix = ColorMix(config: config)
        let command = config.str("wallpaper", "preview")
        let now = ([picture?.path ?? "", command] + mix.names).joined(separator: "|")
        guard now != shown else { return }
        (shown, colors, waiting) = (now, [:], mix.names)
        guard let picture else { return }
        if mix.usesTool {
            guard !command.isEmpty else { return }
            for _ in 0..<3 { ask(command, picture, now) }  // a few at a time, so the Mac stays free for other things
        } else {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let source = WallpaperColors.source(of: picture)
                let all = source.map { source in
                    Dictionary(uniqueKeysWithValues: WallpaperColors.Style.allCases.map { ($0.rawValue, WallpaperColors.palette(source, $0) ?? Data()) })
                }
                DispatchQueue.main.async { if self?.shown == now { self?.colors = all ?? [:] } }
            }
        }
    }
    private func ask(_ command: String, _ picture: URL, _ now: String) {
        guard now == shown, !waiting.isEmpty else { return }
        let style = waiting.removeFirst()
        run("/bin/sh", ["-c", command, "dbar", picture.path, style], limit: 15) { [weak self] data in
            guard let self, now == shown else { return }
            if !data.isEmpty { colors[style] = data }
            ask(command, picture, now)
        }
    }
}
