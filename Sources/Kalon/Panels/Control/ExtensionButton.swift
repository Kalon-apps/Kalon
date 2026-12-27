import AppKit

/// What the bar says about an extension with a button in the control center. The bar runs it; which one it is, is never the extension's to say.
struct ExtensionNews: Codable {
    let id: String, text: String, icon: String?, color: String?, active: Bool, click: String?, rows: Data, files: [String: String]
    init(_ id: String, _ feed: Feed, files: [String: String] = [:]) {
        self.id = id
        self.files = files
        (icon, color, active, click) = (feed.icon, feed.color, feed.active, feed.click)
        text = feed.text.split(whereSeparator: \.isNewline).joined(separator: " ")
        rows = JSON.data(feed.panel) ?? Data()
    }
}

/// An extension's button and its page in the control center. They are drawn at once from what it is, and say more when the bar does.
final class ControlExtension: Source {
    private static var all: [String: ControlExtension] = [:]
    static func of(_ id: String) -> ControlExtension {
        if let known = all[id] { return known }
        let new = ControlExtension()
        all[id] = new
        return new
    }
    static func load(_ news: ExtensionNews) { of(news.id).load(news) }
    /// The address of its page. Kalon's own pages have names without a dot, so an extension called "weather" has a page of its own.
    static func page(_ id: String) -> String { "extension.\(id)" }
    static func id(of page: String) -> String? { page.hasPrefix("extension.") ? String(page.dropFirst("extension.".count)) : nil }

    @Published private(set) var news: ExtensionNews?
    let rows = FeedModel()
    private func load(_ news: ExtensionNews) {
        self.news = news
        rows.load(news.rows, trusted: false, files: news.files)
    }
}

extension Shortcut {
    /// Its name and first icon are from its description, which the person has read, and not from what it says while it runs.
    init(_ ext: Extension) {
        let now = ControlExtension.of(ext.id), page = ControlExtension.page(ext.id)
        func icon() -> String {
            guard let name = now.news?.icon, let dir = Skin.config?.dir, Symbol.exists(name) || FeedPanel.picture(name, of: ext.id, in: dir) != nil else { return ext.icon }
            return name
        }
        self.init(id: ext.id, title: ext.name, action: "", page: page, needs: [now]) { (icon(), now.news?.text ?? "", now.news?.active ?? false) }
        color = { now.news?.color }
        press = { go in if let click = now.news?.click { Actions.perform(click, by: .stranger, widget: ext.id) } else { go(page) } }
    }
}
