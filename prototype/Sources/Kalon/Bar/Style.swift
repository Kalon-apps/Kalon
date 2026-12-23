import AppKit

/// What everything in one bar shares.
struct Look { let config: Config, theme: Theme, vertical: Bool, thickness: CGFloat }

/// One widget's own settings, already combined with those of its group and the whole bar.
struct Style {
    let name: String, look: Look
    var config: Config { look.config }
    var vertical: Bool { look.vertical }

    /// A setting only this widget has.
    func option<T>(_ key: String, _ fallback: T) -> T { config.own(name, key) as? T ?? fallback }
    func option<T>(_ key: String) -> T? { config.own(name, key) as? T }

    func number(_ key: String, _ state: String? = nil) -> CGFloat { config.snum(name, key, state) }
    func text(_ key: String, _ state: String? = nil) -> String { config.sstr(name, key, state) }
    func flag(_ key: String) -> Bool { config.style(name, key) as? Bool ?? true }
    func color(_ key: String, _ state: String? = nil) -> NSColor { look.theme.color(text(key, state)) }
    func paint(_ spec: String) -> NSColor { look.theme.color(spec) }
    func edge(_ key: String, _ side: String) -> CGFloat { Config.edge({ config.style(name, $0) }, key, side) }

    /// How tall the widget's box is, or how wide on a vertical bar.
    var height: CGFloat { Kalon.number(config.style(name, "height")) ?? look.thickness - number("inset") * 2 }
}
