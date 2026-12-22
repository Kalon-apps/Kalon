import SwiftUI

struct ControlCenterPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        SettingCards(m: m, list: SettingsList.of("control"), t: .control)
        Card(title: "Weather") { SettingRows(m: m, list: SettingsList.of("weather"), t: .weather) }
        HStack {
            Button("Show it") { Command.send(["do", "panel.control"]) }
            Text("Opens the control center below your bar.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
        }
    }
}
