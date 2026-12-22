import Foundation

enum WifiKind: WidgetKind {
    static let name = "wifi", needs: [Source] = [WifiSource.shared], clicks = ["click": "panel.wifi", "right_click": "wifi.settings"]

    static func content(_ style: Style) -> WidgetContent? {
        let now = WifiSource.shared.wifi
        return WidgetContent(icon: !now.on ? "wifi.slash" : now.connected ? "wifi" : "wifi.exclamationmark",
                       text: style.option("show_name", false) && !style.vertical ? now.name ?? "" : "",
                       fill: max(0.3, min(1, Double(now.signal + 90) / 40)))
    }
}

enum BluetoothKind: WidgetKind {
    static let name = "bluetooth", needs: [Source] = [BluetoothSource.shared], clicks = ["click": "panel.bluetooth", "right_click": "bluetooth.settings"]

    static func content(_ style: Style) -> WidgetContent? {
        let connected = BluetoothSource.shared.devices.filter(\.connected)
        if connected.isEmpty, style.option("hide_when", "never") == "nothing connected" { return nil }
        let text = connected.count == 1 ? connected[0].battery.map { "\($0)%" } ?? "" : connected.isEmpty ? "" : "\(connected.count)"
        return WidgetContent(icon: "bluetooth", text: style.vertical ? "" : text, color: BluetoothSource.shared.on ? nil : "on_surface_variant/0.45")
    }
}
