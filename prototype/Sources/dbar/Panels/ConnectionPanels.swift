import SwiftUI

enum WifiPanel: PanelKind {
    static let name = "wifi", needs: [Source] = [WifiSource.shared]
    static func view(_: PanelRequest) -> some View { Details() }
    struct Details: View {
        var link = true
        @ObservedObject var source = WifiSource.shared
        private var strength: String {
            switch source.wifi.signal {
            case (-55)...: "Excellent"
            case (-67)...: "Good"
            case (-75)...: "Fair"
            default: "Weak"
            }
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                SwitchHeading(title: "Wi-Fi", on: source.wifi.on, action: "wifi.toggle")
                if source.wifi.connected {
                    if let name = source.wifi.name { Fact("Network", name) } else { LinkRow("Show network name…") { source.askForName() } }
                    Fact("Signal", strength)
                    Fact("Speed", "\(Int(source.wifi.speed)) Mbps")
                }
                if link { LinkRow("Wi-Fi settings…", "wifi.settings") }
            }
        }
    }
}

enum BluetoothPanel: PanelKind {
    static let name = "bluetooth", needs: [Source] = [BluetoothSource.shared], width: CGFloat? = 270
    static func view(_: PanelRequest) -> some View { Details() }
    struct Details: View {
        var link = true
        @ObservedObject var source = BluetoothSource.shared
        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                SwitchHeading(title: "Bluetooth", on: source.on, action: "bluetooth.toggle")
                VStack(spacing: 0) {
                    ForEach(source.devices) { device in
                        Row {
                            source.toggle(device: device.id)
                        } label: {
                            HStack {
                                Circle().fill(ink(device.connected ? "primary" : "on_surface/0.2")).frame(width: 7, height: 7)
                                Text(device.name).lineLimit(1)
                                Spacer()
                                Text(state(device)).foregroundStyle(ink("on_surface_variant"))
                            }
                        }
                    }
                }.padding(.horizontal, -10)
                if source.devices.isEmpty {
                    Text(source.on ? "No paired devices" : "Turn Bluetooth on to see your devices").foregroundStyle(ink("on_surface_variant")).padding(
                        .vertical, 6)
                }
                if link { LinkRow("Bluetooth settings…", "bluetooth.settings") }
            }
        }
        private func state(_ device: BluetoothDevice) -> String {
            if source.busy.contains(device.id) { return device.connected ? "Letting go…" : "Connecting…" }
            if source.silent == device.id { return "No answer" }
            return device.battery.map { "\($0)%" } ?? (device.connected ? "Connected" : "")
        }
    }
}

enum BatteryPanel: PanelKind {
    static let name = "battery", needs: [Source] = [BatterySource.shared], width: CGFloat? = 240
    static func view(_: PanelRequest) -> some View { Details() }
    struct Details: View {
        var link = true
        @ObservedObject var source = BatterySource.shared
        var body: some View {
            if let now = source.battery {
                VStack(spacing: 10) {
                    Heading("Battery", "\(now.percent)%")
                    Slide(value: Double(now.percent) / 100) { _ in }.allowsHitTesting(false)
                    Fact(state(now), now.minutes.map { "\($0 / 60)h \($0 % 60)m \(now.charging ? "to full" : "left")" } ?? "")
                    if link { LinkRow("Battery settings…", "battery.settings") }
                }
            } else {
                Text("This Mac has no battery").foregroundStyle(ink("on_surface_variant"))
            }
        }
        private func state(_ now: Battery) -> String {
            !now.plugged ? "On battery" : now.percent >= 100 ? "Fully charged" : now.charging ? "Charging" : "Plugged in"
        }
    }
}
