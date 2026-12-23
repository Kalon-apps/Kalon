import AppKit

/// What a kind of widget is: the facts it shows, what clicking it does, and what it looks like right now.
///
/// To add one, write a file in `Widgets` and add its name to `WidgetKinds.all`. Its settings go in Resources/settings.toml.
protocol WidgetKind {
    static var name: String { get }
    /// Runs only while such a widget is in the bar.
    static var needs: [Source] { get }
    /// The same for one widget, where its settings decide.
    static func needs(_ name: String, _ config: Config) -> [Source]
    /// What the mouse does unless a person's settings say otherwise.
    static var clicks: [String: String] { get }
    /// What a right click's menu offers besides the settings.
    static var menu: [String] { get }
    /// Long text that may be cut short when the bar gets crowded.
    static var stretches: Bool { get }
    /// What to show. nil hides the widget.
    static func content(_ style: Style) -> WidgetContent?
    /// Most kinds are an icon and some text, and never need this.
    static func view(_ style: Style) -> Widget
}
extension WidgetKind {
    static var needs: [Source] { [] }
    static func needs(_: String, _: Config) -> [Source] { needs }
    static var clicks: [String: String] { [:] }
    static var menu: [String] { [] }
    static var stretches: Bool { false }
    static func content(_: Style) -> WidgetContent? { nil }
    static func view(_ style: Style) -> Widget { ContentWidget(style, self) }
}

struct WidgetContent {
    var icon: String?
    /// All symbols that take turns in this place. The place is as large as the largest, so nothing moves when they change.
    var icons: [String] = []
    var image: NSImage?, text = ""
    /// The longest this text can become, when the place for it shall stay the same.
    var widest = ""
    var detail = "", detailFirst = false
    /// How full a symbol with parts is drawn, such as the waves of the Wi-Fi icon.
    var fill = 1.0
    var color: String?, hint: String?
    /// Text that is too long glides to its end in this many seconds.
    var seconds: Double?
    /// Bars that dance, or stand still, in place of an icon.
    var wave: Bool?
}

enum WidgetKinds {
    static let all: [WidgetKind.Type] = [
        WorkspacesKind.self, ClockKind.self, MusicKind.self, BatteryKind.self, WifiKind.self, BluetoothKind.self, VolumeKind.self, BrightnessKind.self,
        PrivacyKind.self, ModesKind.self, MenuBarIconsKind.self, ActiveAppKind.self, ControlKind.self, NotificationsKind.self, ShelfKind.self, SessionKind.self,
        TextKind.self,
        SpacerKind.self, FeedKind.self, ExtensionKind.self, ProblemKind.self,
    ]
    static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
    /// Kinds that are a widget by themselves. The others need settings or an extension behind them.
    static let builtIn = Set(byName.keys).subtracting(["script", "extension"])
    /// The ones to pick from, each there once. A space or a text is made anew every time instead.
    static let ready = all.map { $0.name }
        .filter { builtIn.contains($0) && !["spacer", "text", "error"].contains($0) }
    static func find(_ type: String) -> WidgetKind.Type { byName[type] ?? UnknownKind.self }
}
