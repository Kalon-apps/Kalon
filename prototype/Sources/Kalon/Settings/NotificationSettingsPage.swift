import SwiftUI

struct NotificationSettingsPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        SettingGroups(m: m, groups: m.groups(SettingsList.of("notifications"), .notifications) + m.groups(SettingsList.of("popups"), .popups))
        Text("Notifications are kept only in memory, until the bar restarts. Nothing is written to disk.").font(.system(size: 11)).foregroundStyle(
            ink("on_surface_variant"))
    }
}
