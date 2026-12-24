import SwiftUI

struct ControlCenterPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        SettingGroups(m: m, groups: m.groups(SettingsList.of("control"), .control) + m.groups(SettingsList.of("weather"), .weather))
        HStack {
            Button("Show it") { Command.send(["do", "panel.control"]) }
            Text("Opens the control center below your bar.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
        }
    }
}
