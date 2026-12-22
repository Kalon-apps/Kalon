import SwiftUI

/// The things people switch most, in one place.
enum ControlPanel: PanelKind {
    static let name = "control", width: CGFloat? = 280
    static let needs: [Source] = [WifiSource.shared, BluetoothSource.shared, SoundSource.output, BrightnessSource.shared, MusicSource.shared]
    static func view(_: PanelRequest) -> some View { Details() }

    struct Details: View {
        @ObservedObject var wifi = WifiSource.shared
        @ObservedObject var bluetooth = BluetoothSource.shared
        @ObservedObject var music = MusicSource.shared
        var body: some View {
            VStack(spacing: 12) {
                HStack {
                    Text("Control center").font(face(14, .semibold)); Spacer()
                    Button { Actions.perform("settings.open") } label: { Symbol(name: "gearshape.fill", size: 13).frame(width: 24, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).help("Bar settings").accessibilityLabel("Bar settings")
                }
                HStack(spacing: 8) {
                    Tile(icon: wifi.wifi.on ? "wifi" : "wifi.slash", title: "Wi-Fi", detail: !wifi.wifi.on ? "Off" : wifi.wifi.name ?? (wifi.wifi.connected ? "Connected" : "Not connected"), on: wifi.wifi.on) { Actions.perform("wifi.toggle") }
                    Tile(icon: "bluetooth", title: "Bluetooth", detail: bluetooth.on ? bluetooth.devices.first(where: \.connected)?.name ?? "On" : "Off", on: bluetooth.on) { Actions.perform("bluetooth.toggle") }
                }
                BrightnessLevel(); OutputLevel()
                if music.song != nil { Divider().overlay(ink("outline_variant")); MusicPanel.Details() }
            }
        }
    }
}
