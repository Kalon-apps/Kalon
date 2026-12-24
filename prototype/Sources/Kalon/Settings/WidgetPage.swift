import SwiftUI

/// One widget or group: what only it has, and below, folded, everything that can differ from the rest. The same for every one of them.
struct WidgetPage: View {
    @ObservedObject var m: SettingsModel
    /// "widget.clock" or "group.system"
    let pick: String
    private var name: String { String(pick.drop { $0 != "." }.dropFirst()) }
    var body: some View { if pick.hasPrefix("group.") { group } else { widget } }

    @ViewBuilder private var group: some View {
        title(name, "rectangle.3.group", "Text settings here reach every widget in the group. The box is the group's own.")
        groups(m.groups(SettingsList.of("group"), .group(name)))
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
        let all = m.groups(m.ownSettings(name) + SettingsList.shared(with: type), .widget(name))
        if type == "workspaces" { groups(all, kinds: true) } else { groups(all) }
        HStack {
            let shown = m.shown.widgets.contains(name)
            Button(shown ? "Take out of \(m.wordsForBar)" : "Put in \(m.wordsForBar)") {
                m.move("w:" + name, to: shown ? .out : .end("right"))
                if shown { m.widget = nil }
            }
            if m.canDelete(name) { Button("Delete this widget") { m.delete(name) } }
        }
    }
    /// Its own settings first, and the others by subject.
    @ViewBuilder private func groups(_ all: [SettingGroup], kinds: Bool = false) -> some View {
        let shared = m.kind.isEmpty || !kinds ? all.filter { !$0.title.isEmpty } : m.groups(SettingsList.of("state"), .state(name, m.kind))
        SettingGroups(m: m, groups: all.filter(\.title.isEmpty))
        if kinds { kindPicker }
        SettingGroups(m: m, groups: shared, opens: 0)
        OpenEverything(m: m, groups: shared)
    }
    /// The current workspace, those in use and the empty ones can each look different. The groups below are about the picked one.
    private var kindPicker: some View {
        let kinds = [("", "Whole widget"), ("focused", "Current"), ("occupied", "In use"), ("empty", "Empty")]
        let changed = kinds.filter { kind in !kind.0.isEmpty && !m.groups(SettingsList.of("state"), .state(name, kind.0)).allSatisfy { $0.changed == 0 } }
        return VStack(alignment: .leading, spacing: 8) {
            Segments(options: kinds.map(\.1), value: kinds.first { $0.0 == m.kind }?.1 ?? "", marked: Set(changed.map(\.1))) { picked in
                m.kind = kinds.first { $0.1 == picked }?.0 ?? ""
            }
            Text(
                m.kind.isEmpty
                    ? "How the widget looks. The current workspace, those in use and the empty ones can each differ. A dot marks those that do."
                    : "Only for \(["focused": "the current workspace", "occupied": "workspaces in use", "empty": "empty workspaces"][m.kind] ?? ""). What is not set here is as for the whole widget."
            ).font(.system(size: 12)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4).fixedSize(horizontal: false, vertical: true)
        }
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
