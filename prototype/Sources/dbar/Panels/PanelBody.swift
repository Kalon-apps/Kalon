import SwiftUI

struct PanelBody: View {
    let kind: String, widget: String
    @ObservedObject var s = Store.shared
    var body: some View {
        switch kind {
        case "calendar": CalendarPanel()
        case "music": MusicPanel(s: s).frame(width: 290)
        case "volume": VStack(alignment: .leading, spacing: 8) { volume; Row { Actions.perform("panel.microphone") } label: { HStack { Symbol(name: "mic.fill", size: 12).frame(width: 20); Text("Microphone…") } }.padding(.horizontal, -10) }.frame(width: 260)
        case "brightness": brightness.frame(width: 260)
        case "microphone": MicPanel().frame(width: 270)
        case "wifi": wifi.frame(width: 260)
        case "bluetooth": bluetooth.frame(width: 270)
        case "battery": battery.frame(width: 240)
        case "script": script.frame(width: 260)
        case "control":
            VStack(spacing: 12) {
                HStack { Text("Control center").font(face(14, .semibold)); Spacer(); Button { Actions.perform("settings.open") } label: { Symbol(name: "gearshape.fill", size: 13).frame(width: 24, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).help("Bar settings") }
                HStack(spacing: 8) {
                    Tile(icon: s.wifi.on ? "wifi" : "wifi.slash", title: "Wi-Fi", detail: s.wifi.on ? s.wifi.name ?? (s.wifi.connected ? "Connected" : "Not connected") : "Off", on: s.wifi.on) { Actions.perform("wifi.toggle") }
                    Tile(icon: "bluetooth", title: "Bluetooth", detail: s.btOn ? s.btDevices.first { $0.connected }?.name ?? "On" : "Off", on: s.btOn) { Actions.perform("bluetooth.toggle") }
                }
                brightness; volume
                if s.music != nil { Divider().overlay(ink("outline_variant")); MusicPanel(s: s) }
            }.frame(width: 280)
        default: Text("There is no panel called “\(kind)”.")
        }
    }
    func head(_ t: String, _ d: String) -> some View { HStack { Text(t).fontWeight(.semibold); Spacer(); Text(d).foregroundStyle(ink("on_surface_variant")).monospacedDigit() } }
    var volume: some View {
        VStack(spacing: 10) {
            head("Volume", s.muted ? "Muted" : "\(Int((s.volume * 100).rounded()))%")
            HStack(spacing: 10) {
                Button { Actions.perform("volume.mute") } label: { Symbol(name: s.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 22) }.buttonStyle(.plain)
                Slide(value: Double(s.volume)) { VolumeSource.shared.set(Float($0)) }
            }
        }
    }
    func title(_ t: String, on: Bool, _ a: String) -> some View { HStack { Text(t).font(face(15, .semibold)); Spacer(); Switch(on: on) { Actions.perform(a) } } }
    func fact(_ t: String, _ d: String) -> some View { HStack { Text(t).foregroundStyle(ink("on_surface_variant")); Spacer(); Text(d).monospacedDigit().lineLimit(1) } }
    var brightness: some View {
        VStack(spacing: 10) {
            head("Brightness", "\(Int((s.brightness * 100).rounded()))%")
            HStack(spacing: 10) { Symbol(name: "sun.max.fill").frame(width: 22); Slide(value: Double(s.brightness)) { BrightnessSource.shared.set(Float($0)) } }
        }
    }
    var wifi: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Wi-Fi", on: s.wifi.on, "wifi.toggle")
            if s.wifi.connected {
                if let n = s.wifi.name { fact("Network", n) } else { Row { WifiSource.shared.askForName() } label: { Text("Show network name…") }.padding(.horizontal, -10) }
                fact("Signal", s.wifi.rssi > -55 ? "Excellent" : s.wifi.rssi > -67 ? "Good" : s.wifi.rssi > -75 ? "Fair" : "Weak"); fact("Speed", "\(Int(s.wifi.rate)) Mbps")
            }
            VStack(spacing: 0) {
                Row { Actions.perform("wifi.settings") } label: { Text("Wi-Fi settings…") }
            }.padding(.horizontal, -10)
        }
    }
    var bluetooth: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Bluetooth", on: s.btOn, "bluetooth.toggle")
            VStack(spacing: 0) {
                ForEach(s.btDevices) { d in
                    Row { BluetoothSource.shared.toggle(device: d.id) } label: {
                        HStack { Circle().fill(ink(d.connected ? "primary" : "on_surface/0.2")).frame(width: 7, height: 7); Text(d.name).lineLimit(1); Spacer()
                            Text(d.battery.map { "\($0)%" } ?? (d.connected ? "Connected" : "")).foregroundStyle(ink("on_surface_variant")) }
                    }
                }
                if s.btDevices.isEmpty { Text(s.btOn ? "No paired devices" : "Turn Bluetooth on to see your devices").foregroundStyle(ink("on_surface_variant")).padding(10) }
                Row { Actions.perform("bluetooth.settings") } label: { Text("Bluetooth settings…") }
            }.padding(.horizontal, -10)
        }
    }
    var battery: some View {
        let b = s.battery ?? Battery()
        return VStack(spacing: 10) {
            head("Battery", "\(b.percent)%")
            Capsule().fill(ink("on_surface/0.14")).frame(height: 8).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(ink("primary")).frame(width: g.size.width * Double(b.percent) / 100) } }
            fact(b.charging && b.percent < 100 ? "Charging" : b.plugged && b.percent >= 100 ? "Fully charged" : b.plugged ? "Plugged in" : "On battery", b.minutes > 0 ? "\(b.minutes / 60)h \(b.minutes % 60)m \(b.charging ? "to full" : "left")" : "")
            Row { Actions.perform("battery.settings") } label: { Text("Battery settings…") }.padding(.horizontal, -10)
        }
    }
    var script: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array((s.scripts[widget]?.panel ?? []).enumerated()), id: \.offset) { _, i in
                let text = i["text"] as? String ?? "", v = i["value"] as? Double ?? 0, a = i["action"] as? String ?? ""
                switch i["type"] as? String {
                case "button": Row { Actions.perform(a, widget: widget) } label: { Text(text) }.padding(.horizontal, -10)
                case "progress": head(text, "\(Int(v * 100))%"); Slide(value: v) { _ in }.allowsHitTesting(false)
                case "slider": head(text, ""); Slide(value: v, live: false) { Actions.perform(a.replacingOccurrences(of: "{value}", with: String(format: "%.2f", $0)), widget: widget, value: $0) }
                case "note": Text(text).font(face(11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                default: HStack(spacing: 9) {
                    if let icon = i["icon"] as? String { Symbol(name: icon, size: 13).frame(width: 20) }
                    Text(text); Spacer(); Text(i["detail"] as? String ?? "").foregroundStyle(ink("on_surface_variant")).monospacedDigit()
                }
                }
            }
        }
    }
}
