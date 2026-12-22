import Foundation

/// What the bar tells the panel program, one line of JSON each.
enum PanelOrder: Codable {
    case open(PanelRequest), close, feed(widget: String, panel: Data), notes(NoteSource.State), toast(Note, Place), held([String])
    /// Where the bar is, so nothing covers it.
    struct Place: Codable { let bar: CGRect, edge: String }
}

/// What the panel program tells the bar.
enum PanelReply: Codable {
    case closed
    case openPanel(String, widget: String?), openMenu(String), openSettings(String)
    case send(String, value: SentValue?, widget: String), change(String), command(String, widget: String?), bar(String), volume(String, Float), note(NoteAct, String?), held(HeldAct)
}

/// Which panel, and where it belongs.
struct PanelRequest: Codable {
    /// A page of it may follow, as in "control.sound".
    var kind: String, widget = ""
    /// The widget that asked, and the bar it is in, in screen coordinates.
    var anchor: CGRect, bar: CGRect, edge: String
    /// Another app's menu bar item, for the kind "menu".
    var menu: AppMenu?
    /// A script's or an extension's own panel, and whether its buttons may run commands.
    var feed: Data?, trusted = false

    struct AppMenu: Codable, Equatable { let pid: pid_t, index: Int, name: String }
    var page: String? { kind.split(separator: ".", maxSplits: 1).dropFirst().first.map(String.init) }
    /// The same request again means: close it.
    var identity: String { kind + "/" + widget + (menu.map { "/\($0.pid)/\($0.index)" } ?? "") }
}

/// Messages between the two, as lines.
enum Wire {
    static func line(_ message: some Encodable) -> Data { (try? JSONEncoder().encode(message)) ?? Data() }
    static func read<T: Decodable>(_ type: T.Type, _ line: Data) -> T? { try? JSONDecoder().decode(type, from: line) }
}
