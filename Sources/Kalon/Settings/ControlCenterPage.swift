import SwiftUI

struct ControlCenterPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        SettingGroups(
            m: m,
            groups: m.groups(SettingsList.of("control"), .control) + m.groups(SettingsList.of("calendar"), .calendar)
                + m.groups(SettingsList.of("weather"), .weather))
        if m.config.flag("calendar", "events") {
            HStack {
                Button("Which calendars…") { Command.send(["do", "panel.calendar.choose"]) }
                Text("Opens the calendar on their list.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
            }
        }
        HStack {
            Button("Show it") { Command.send(["do", "panel.control"]) }
            Text("Opens the control center below your bar.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
        }
    }
}
