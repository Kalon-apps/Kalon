import Foundation

/// What the bar tells the panel program, one line of JSON each.
enum PanelOrder: Codable {
    case open(PanelRequest)
    case close
    case feed(widget: String, panel: Data, trusted: Bool, files: [String: String])
    /// What an extension with a button in the control center shows now.
    case button(ExtensionNews)
    case notes(NoteSource.State)
    case toast(Note, Place)
    case held([String])
    /// Files for the AirDrop window. The bar never loads what that needs.
    case airDrop([String])
    /// Where the bars are, so nothing covers one, and the screen it belongs on.
    struct Place: Codable { let screen: CGRect, bars: [Standing] }
}

/// What the panel program tells the bar.
enum PanelReply: Codable {
    case closed
    case openPanel(String, widget: String?)
    case openMenu(String)
    case openSettings(String)
    case send(String, value: SentValue?, widget: String)
    case change(String)
    case command(String, widget: String?)
    case bar(String)
    case icon(String, shown: Bool)
    case volume(String, Float)
    case note(NoteAct, String?)
    case held(HeldAct)
    /// The colours of the wallpaper being looked at, that this is over, and that this one was taken. Without the last they end with the picker.
    case preview(Data)
    case previewEnded
    case previewKept
    case star(wallpaper: String)
    /// How the wallpaper picker lays out its tiles from now on.
    case pickerLook(String)
    /// The buttons of the control center, as they were just arranged there.
    case buttons(ButtonOrder)
    /// A setting of one widget, written as it stands in the file.
    case put(widget: String, key: String, literal: String)
    case calendar(CalendarChange)
}

/// Which panel, and where it belongs.
struct PanelRequest: Codable {
    /// The one that is no panel at the bar, but fills the screen below it.
    static let wallpapers = "wallpapers"
    /// Where the settings app has everything about the wallpaper picker.
    static let pickerPage = "colors.picker"
    /// A page of it may follow, as in "control.sound".
    var kind: String, widget = ""
    /// The widget that asked, and the bar it is in, in screen coordinates.
    var anchor: CGRect, bar: CGRect, edge: String
    /// That bar's name, and all the bars in sight.
    var name = Config.main, bars: [Standing] = []
    /// Another app's menu bar item, for the kind "menu".
    var menu: AppMenu?
    /// A script's or an extension's own panel, and whether its buttons may run commands.
    var feed: Data?, trusted = false
    /// The last screenshot and film, when they may be dragged out of it.
    var files: [String: String]?
    /// The last minute of the graphs, for the control center.
    var past: [LoadTrail.Moment]?

    /// Which one of its app: the place among `count` it had, and what the app said about it.
    struct AppMenu: Codable, Equatable { let pid: pid_t, index: Int, name: String, count: Int, said: String }
    var page: String? { kind.split(separator: ".", maxSplits: 1).dropFirst().first.map(String.init) }
    /// At the same bar, on the same screen. One that hides may just be on its way.
    func isAt(_ other: PanelRequest) -> Bool { name == other.name && (bar == other.bar || bar.intersects(other.bar)) }
    /// The same request again means: close it.
    var identity: String { kind + "/" + widget + (menu.map { "/\($0.pid)/\($0.index)" } ?? "") }
}

/// Messages between the two, as lines.
enum Wire {
    static func line(_ message: some Encodable) -> Data { (try? JSONEncoder().encode(message)) ?? Data() }
    static func read<T: Decodable>(_ type: T.Type, _ line: Data) -> T? { try? JSONDecoder().decode(type, from: line) }
}
