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

extension SettingsModel {
    /// The prefix of a kind of row, for the box beside its switch.
    func prefix(_ t: Target, _ key: String) -> LauncherPrefix? { t == .shows ? row(key).flatMap(launcher.prefix) : nil }
    /// Without text the row has no prefix of its own. The launcher says what can't be one.
    func setPrefix(_ key: String, _ text: String, then done: @escaping (Bool) -> Void = { _ in }) {
        guard let path = row(key)?.prefix else { return }
        let text = text.trimmingCharacters(in: .whitespaces)
        changeLauncher([Launcher.Change(path: path, value: text.isEmpty ? nil : text)], then: done)
    }
}

/// The small box for a prefix. One that was refused goes out of it again.
struct PrefixBox: View {
    let m: SettingsModel, key: String, name: String, prefix: LauncherPrefix
    @State private var tries = 0
    var body: some View {
        Entry(value: prefix.text, width: 58, hint: prefix.otherwise.isEmpty ? "none" : prefix.otherwise) { m.setPrefix(key, $0) { if !$0 { tries += 1 } } }
            .id(tries).multilineTextAlignment(.center).help("Show these only after you typed this").accessibilityLabel("Prefix of \(name)")
    }
}

/// What the launcher's list holds: one switch for each kind of row.
struct LauncherShows: View {
    @ObservedObject var m: SettingsModel
    @AppStorage("everything") private var everything = false
    var body: some View {
        if m.prefix(.shows, "links") != nil {
            Text("The small box is for a prefix: rows with one are only listed after you type it. With / for saved links, “/ git” searches just those.")
                .foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
        }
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
        if everything {
            PairsCard(
                m: m, title: "Prefixes of other commands",
                about: "By the beginning of their ids, such as script:lua:work-, or by the whole id of one command. Left empty, they are in the normal list.",
                path: ["prefix", "commands"], name: "Id", value: "Prefix")
        }
        LauncherSettings(m: m, path: ["show"], folded: true)
    }
}
