import SwiftUI

/// What a panel is. To add one, write a file here and add its name to `PanelKinds.all`; `panel.NAME` then opens it.
protocol PanelKind {
    static var name: String { get }
    /// Runs only while the panel is open.
    static var needs: [Source] { get }
    static var width: CGFloat? { get }
    associatedtype Content: View
    @ViewBuilder static func view(_ request: PanelRequest) -> Content
}
extension PanelKind {
    static var needs: [Source] { [] }
    static var width: CGFloat? { 260 }
    static func body(_ request: PanelRequest) -> AnyView { AnyView(view(request).frame(width: width)) }
}

enum PanelKinds {
    static let all: [any PanelKind.Type] = [
        ControlPanel.self, CalendarPanel.self, MusicPanel.self, VolumePanel.self, MicrophonePanel.self, BrightnessPanel.self,
        WifiPanel.self, BluetoothPanel.self, BatteryPanel.self, SessionPanel.self, ShelfPanel.self, FeedPanel.self, AppMenuPanel.self, BarMenuPanel.self,
        WidgetMenuPanel.self,
    ]
    /// "control.sound" is the control center, opened on its sound page.
    static func find(_ name: String) -> (any PanelKind.Type)? { all.first { $0.name == name.split(separator: ".").first.map(String.init) } }
}
