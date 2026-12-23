import SwiftUI

struct NotificationSettingsPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        SettingCards(m: m, list: SettingsList.of("notifications"), t: .notifications, title: "From apps")
        SettingCards(m: m, list: SettingsList.of("popups"), t: .popups, title: "When something changes")
        Text("Notifications are kept only in memory, until the bar restarts. Nothing is written to disk.").font(.system(size: 11)).foregroundStyle(
            ink("on_surface_variant"))
    }
}
