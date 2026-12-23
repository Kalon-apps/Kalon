import SwiftUI

/// One widget or group: its own options, its clicks, and, for those who want it, everything that can differ from the rest.
struct WidgetPage: View {
    @ObservedObject var m: SettingsModel
    /// "widget.clock" or "group.system"
    let pick: String
    @State private var state = "focused"
    private var name: String { String(pick.drop { $0 != "." }.dropFirst()) }
    var body: some View { if pick.hasPrefix("group.") { group } else { widget } }

    @ViewBuilder private var group: some View {
        title(name, "rectangle.3.group", "Text settings here reach every widget in the group. The box is the group's own.")
        SettingCards(m: m, list: SettingsList.of("group"), t: .group(name), basics: ["enabled", "background", "gap", "separator", "fold"])
        Button("Split up this group") {
            m.ungroup(name)
            m.widget = nil
        }
    }
    @ViewBuilder private var widget: some View {
        let type = m.config.type(name)
        let about = SettingsModel.about(name, m.config)
        let ext = Extension.installed(name, m.dir)
        title(
            about.name, about.icon,
            ext?.about ?? "Faded values come from \(m.shown.groupOf[name].map { "the group “\($0)” or " } ?? "")the look of the whole bar.")
        let own = ext?.settings ?? SettingsList.of("widget." + type)
        if !own.isEmpty { Card { SettingRows(m: m, list: own.filter { !$0.hidden }, t: .widget(name)) } }
        if type == "workspaces" { states }
        SettingCards(m: m, list: SettingsList.shared(with: type), t: .widget(name), basics: ["click", "right_click"])
        HStack {
            let shown = m.shown.widgets.contains(name)
            Button(shown ? "Take out of \(m.wordsForBar)" : "Put in \(m.wordsForBar)") {
                m.move("w:" + name, to: shown ? .out : .end("right"))
                if shown { m.widget = nil }
            }
            if m.canDelete(name) { Button("Delete this widget") { m.delete(name) } }
        }
    }
    /// The current workspace, those in use and the empty ones can each look different.
    @ViewBuilder private var states: some View {
        let names = [("focused", "Current"), ("occupied", "In use"), ("empty", "Empty")]
        VStack(alignment: .leading, spacing: 10) {
            Text("Each kind of workspace").font(.system(size: 14, weight: .semibold))
            Segments(options: names.map(\.1), value: names.first { $0.0 == state }!.1) { picked in state = names.first { $0.1 == picked }!.0 }
        }
        SettingCards(m: m, list: SettingsList.of("state"), t: .state(name, state), title: "", basics: ["foreground", "background", "width"]).id(state)
        Text("All workspaces").font(.system(size: 14, weight: .semibold))
    }
    private func title(_ name: String, _ icon: String, _ about: String) -> some View {
        HStack(spacing: 12) {
            Symbol(name: icon, size: 18).frame(width: 40, height: 40).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 16, weight: .semibold))
                Text(about).font(.system(size: 12)).foregroundStyle(ink("on_surface_variant"))
            }
        }
    }
}
