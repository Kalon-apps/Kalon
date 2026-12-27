import SwiftUI

struct ControlCenterPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        SettingGroups(m: m, groups: m.groups(SettingsList.of("control"), .control) + m.groups(SettingsList.of("calendar"), .calendar))
        if m.config.flag("calendar", "events") {
            HStack {
                Button("Which calendars…") { Command.send(["do", "panel.calendar.choose"]) }
                Text("Opens the calendar on their list.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
            }
        }
        SettingGroups(m: m, groups: m.groups(SettingsList.of("weather"), .weather))
        HStack {
            Button("Show it") { Command.send(["do", "panel.control"]) }
            Button("Edit the buttons there") { Command.send(["do", "panel.control.edit"]) }
            Text("Opens the control center below your bar.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
        }
    }
}
