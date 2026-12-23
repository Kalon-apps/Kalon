import Foundation

/// The colours the bar wears while the person only looks at a wallpaper. They live here and nowhere else: when the picker closes,
/// or its program ends for whatever reason, the bar is back in its own colours.
final class ColorPreview {
    /// What the bar wears instead of its own colours, or nil.
    private(set) var theme: Theme?
    /// The bar has to be drawn again.
    var changed: () -> Void = {}
    /// How long the colours of a wallpaper that was taken may be on their way.
    var patience = 15.0
    private var config: Config?, own: Theme?, worn: Data?, kept: Timer?

    /// The settings and the bar's own colours, each time they are read.
    func use(_ config: Config, _ theme: Theme) {
        let arrived = kept != nil && own?.roles != theme.roles
        (self.config, own) = (config, theme)
        guard let worn else { return }
        if arrived || !ThemeJob.makesOwn(config) { forget() } else { self.theme = Theme(config: config, data: worn, worn: true) }
    }
    /// Only for a bar that takes its colours from the wallpaper.
    func wear(_ colors: Data) {
        guard let config, let own, ThemeJob.makesOwn(config) else { return }
        let before = theme ?? own
        kept?.invalidate()
        kept = nil
        worn = colors
        theme = Theme(config: config, data: colors, worn: true)
        if theme?.roles != before.roles { changed() }
    }
    /// The wallpaper was taken. Its colours stay on until they are the bar's own.
    func keep() {
        guard worn != nil else { return }
        kept = .scheduledTimer(withTimeInterval: patience, repeats: false) { [weak self] _ in self?.takeOff() }
    }
    func end() { if kept == nil { takeOff() } }

    private func takeOff() {
        let before = theme
        forget()
        if let before, before.roles != own?.roles { changed() }
    }
    private func forget() {
        kept?.invalidate()
        (theme, worn, kept) = (nil, nil, nil)
    }
}
