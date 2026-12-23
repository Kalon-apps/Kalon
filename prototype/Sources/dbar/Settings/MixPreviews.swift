import Foundation

/// What each way of mixing would make of a wallpaper.
final class MixPreviews: ObservableObject {
    @Published private(set) var colors: [String: Data] = [:]
    private var shown: URL?

    func show(_ picture: URL?) {
        guard picture != shown else { return }
        (shown, colors) = (picture, [:])
        guard let picture else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let source = WallpaperColors.source(of: picture)
            let all = source.map { source in
                Dictionary(uniqueKeysWithValues: WallpaperColors.Style.allCases.map { ($0.rawValue, WallpaperColors.palette(source, $0) ?? Data()) })
            }
            DispatchQueue.main.async { if self?.shown == picture { self?.colors = all ?? [:] } }
        }
    }
}
