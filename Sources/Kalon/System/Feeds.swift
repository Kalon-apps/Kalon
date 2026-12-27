import Foundation

enum JSON {
    /// Foundation ends the whole program over a number it cannot write, so this looks first.
    static func data(_ value: Any, _ options: JSONSerialization.WritingOptions = []) -> Data? {
        JSONSerialization.isValidJSONObject(value) ? try? JSONSerialization.data(withJSONObject: value, options: options) : nil
    }
}

/// What a script, an extension or another program says one widget should show.
struct Feed {
    var text = "", icon: String?, color: String?, panel: [Table] = []
    /// How long this text is there. One that is too long for the bar glides to its end in that time.
    var seconds: Double?
    /// Moving bars in place of the text, on a bar at the side of the screen, and as the icon named "wave". false: they stand still.
    var wave: Bool?
    /// What a click on the widget does, in place of opening its panel.
    var click: String?
    /// Its button in the control center is lit, like that of anything that is switched on.
    var active = false
    /// It is in the middle of something, such as counting down. An extension with only a button in the control center goes on when that
    /// closes, and shows in the bar until it is done.
    var running = false
    /// Only a command the person wrote into their own settings may have buttons that run commands.
    var trusted = false

    init(text: String = "", icon: String? = nil, color: String? = nil, panel: [Table] = []) {
        self.text = text
        self.icon = icon
        self.color = color
        self.panel = panel
    }
    /// Plain text, or JSON: { "text", "icon", "color", "click", "seconds", "wave", "active", "running", "panel": [{ "type": "text | note | button | buttons |
    /// check | switch | choice | picture | input | slider | progress", ... }] }
    init(_ data: Data, trusted: Bool = false, links: Bool = true) {
        self.trusted = trusted
        let whole = try? JSONSerialization.jsonObject(with: data)
        if (whole as? [Any])?.isEmpty == true { return }  // how Lua writes a table with nothing in it
        guard let json = whole as? Table else {
            text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            shorten()
            return
        }
        text = json["text"] as? String ?? ""
        icon = json["icon"] as? String
        seconds = (json["seconds"] as? Double).flatMap { $0 > 0 && $0 < 3600 ? $0 : nil }
        wave = json["wave"] as? Bool
        active = json["active"] as? Bool ?? false
        running = json["running"] as? Bool ?? false
        click = (json["click"] as? String).flatMap { $0.isEmpty || $0.count > 200 || (!links && $0.hasPrefix("link.")) ? nil : $0 }
        color = (json["color"] as? String).flatMap { Theme.isColor($0) ? $0 : nil }
        panel = Array((json["panel"] as? [Table] ?? []).prefix(60)).filter(JSONSerialization.isValidJSONObject)
        if !links {
            func isLink(_ row: Table) -> Bool { (row["action"] as? String)?.hasPrefix("link.") == true }
            panel.removeAll(where: isLink)
            for index in panel.indices { if let items = panel[index]["items"] as? [Table] { panel[index]["items"] = items.filter { !isLink($0) } } }
        }
        shorten()
    }
    private mutating func shorten() { if text.count > 300 { text = text.prefix(300) + "…" } }
}

/// The latest word from every script and extension, by widget name.
final class FeedSource: Source {
    static let shared = FeedSource()
    @Published private(set) var feeds: [String: Feed] = [:]
    /// Also hears each change by widget name, to pass it on to an open panel.
    var heard: (String, Feed) -> Void = { _, _ in }

    func accept(_ feed: Feed, for widget: String) {
        waiting[widget] = nil
        feeds[widget] = feed
        heard(widget, feed)
        changed()
    }
    func forget(_ widget: String) {
        waiting[widget] = nil
        feeds[widget] = nil
    }

    /// For helpers that talk all the time: only the newest word counts, twenty times a second at most.
    func accept(_ line: Data, trusted: Bool, links: Bool = true, for widget: String) {
        let quiet = waiting[widget] == nil
        waiting[widget] = line
        guard quiet else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            if let self, let line = waiting[widget] { accept(Feed(line, trusted: trusted, links: links), for: widget) }
        }
    }
    private var waiting: [String: Data] = [:]
}
