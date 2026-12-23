import SwiftUI

extension SettingsModel {
    private func row(_ key: String) -> LauncherRow? { launcher.rows.first { $0.setting.key == key } }
    /// The bar's own commands can only show when they were added.
    private func isMissing(_ row: LauncherRow) -> Bool { row.hides == LauncherCommands.ids && !LauncherCommands.connected(store) }
    /// Whether such rows are in the launcher's list.
    func showsInLauncher(_ key: String) -> Bool? { row(key).map { launcher.shows($0) && !isMissing($0) } }
    /// Puts such rows into the list or takes them out. nil is how the launcher starts.
    func showInLauncher(_ key: String, _ on: Bool?) {
        guard let row = row(key) else { return }
        let show = on ?? (row.setting.fallback as? Bool ?? true)
        if show, isMissing(row) { launcherCommands(true) }
        launcher.read()
        changeLauncher(launcher.changes(row, show: show))
    }
}

/// What the launcher's list holds: one switch for each kind of row.
struct LauncherShows: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        SettingCards(m: m, list: m.launcher.rows.map(\.setting), t: .shows, folds: false)
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Leave out a single command")
                    Text("For a single app, choose Bury among its actions in the launcher.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("Choose…") { m.launcherPart = "commands" }
            }.padding(14)
        }
        LauncherSettings(m: m, path: ["show"], folded: true)
    }
}
