import SwiftUI

extension SettingsModel {
    /// One change to the launcher's file. The launcher is asked whether it likes the result; if not, the old text comes back.
    func setLauncher(_ path: [String], _ key: String, _ value: Any?, undoing: Bool = false, then done: @escaping (Bool) -> Void = { _ in }) {
        launcher.read()
        let before = launcher.table.get(path + [key])
        let old = launcher.text
        let new = TomlEdit.set(old, path, key, value)
        guard !old.isEmpty, new != old else {
            done(false)
            return
        }
        do { try launcher.write(new) } catch {
            note = error.localizedDescription
            done(false)
            return
        }
        objectWillChange.send()
        Launcher.accepts { [weak self] accepted in
            guard let self else { return }
            if !accepted {
                launcher.read()
                if launcher.text == new { try? launcher.write(old) }
                note = "The launcher did not accept that, so nothing was changed."
                objectWillChange.send()
            } else if !undoing {
                remember(.launcher(path, key, before))
            }
            done(accepted)
        }
    }
}

struct LauncherPage: View {
    @ObservedObject var m: SettingsModel
    @State private var open: Set<String> = []
    @AppStorage("everything") private var everything = false
    var body: some View {
        if !Raymarch.installed {
            missing
        } else {
            let on = Raymarch.connected(m.store)
            let match = m.config.root.get(["launcher", "match_colors"]) as? Bool ?? false
            let shaped = m.config.root.get(["launcher", "match_shape"]) as? Bool ?? false
            Card(title: "The bar and the launcher together") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bar commands in the launcher")
                        Text("Settings, position, look, colours, hide and control center.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
                    }
                    Spacer()
                    Switch(on: on) { m.raymarch(!on) }
                }.padding(.leading, 14).padding(.trailing, 48).padding(.vertical, 10)
                line
                SettingRows(m: m, list: SettingsList.of("launcher").filter { $0.key.hasPrefix("match_") }, t: .pair)
            }
            Segments(options: ["look", "search", "shortcuts", "features"], value: m.launcherPart) { m.launcherPart = $0 }
            switch m.launcherPart {
            case "search":
                cards([""])
                cards(["search"])
            case "shortcuts": shortcuts
            case "features": features
            default:
                cards(["appearance"], hide: Set(match ? Launcher.match.map(\.0) : []).union(shaped ? Launcher.shape : []))
                if match {
                    Text("The colours follow the bar. Turn that off above to choose them here.").font(.system(size: 12)).foregroundStyle(
                        ink("on_surface_variant"))
                }
            }
        }
    }
    private var line: some View { Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14) }
    private func rows(_ l: [Setting], _ path: [String]) -> some View {
        ForEach(Array(l.enumerated()), id: \.element.key) { i, s in
            if i > 0 { line }
            SettingRow(m: m, s: s, t: .launcher(path)).id(path.joined() + s.key)
        }
    }
    @ViewBuilder private func cards(_ p: [String], hide: Set<String> = []) -> some View {
        let path = p.filter { !$0.isEmpty }
        let mine = SettingsList.launcher.filter { $0.places == [(["launcher"] + path).joined(separator: ".")] && !hide.contains($0.key) }
        let more = m.launcher.rest(path).filter { !hide.contains($0.key) }
        ForEach(mine.map(\.section).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { sec in
            Card(title: sec) { rows(mine.filter { $0.section == sec }, path) }
        }
        if !more.isEmpty {
            if everything { Card(title: "Everything else") { rows(more, path) } }
            Button {
                everything.toggle()
            } label: {
                HStack(spacing: 7) {
                    Symbol(name: everything ? "chevron.up" : "chevron.down", size: 10)
                    Text(everything ? "Show fewer settings" : "Show every setting (\(more.count) more)")
                }.padding(.vertical, 4).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(ink("primary"))
        }
    }
    @ViewBuilder private var shortcuts: some View {
        Card(title: "Open the launcher") { rows(SettingsList.launcher.filter { $0.key == "hotkey" }, []) }
        let keys = (m.launcher.table.get(["hotkeys", "commands"]) as? Table ?? [:]).keys.sorted()
        if !keys.isEmpty {
            Card(title: "Work anywhere on your Mac") {
                rows(
                    keys.map { k in
                        Setting([
                            "in": ["launcher.hotkeys.commands"] as [Any], "key": k,
                            "name": k.split(separator: ":").last.map { Launcher.title(String($0)) } ?? k,
                            "help": k.split(separator: ":").first.map { Launcher.title(String($0)) } ?? "", "type": "shortcut",
                        ])
                    }, ["hotkeys", "commands"])
                Text("To add one, select a command in the launcher and choose Actions, Set Hotkey.").font(.system(size: 11)).foregroundStyle(
                    ink("on_surface_variant")
                ).padding(14)
            }
        }
        Card(title: "Inside the launcher") { rows(m.launcher.rest(["keybinds"]), ["keybinds"]) }
    }
    private var features: some View {
        Card {
            ForEach(Array(m.launcher.features.enumerated()), id: \.element) { i, n in
                let path = ["extensions", n]
                let on = m.launcher.table.get(path + ["enabled"]) as? Bool ?? false
                let more = m.launcher.rest(path)
                if i > 0 { line }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Launcher.title(n)).fontWeight(.medium)
                        if let h = m.launcher.notes["extensions." + n] {
                            Text(h).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    if !more.isEmpty {
                        Button {
                            if open.contains(n) { open.remove(n) } else { open.insert(n) }
                        } label: {
                            HStack(spacing: 5) {
                                Text("Options")
                                Symbol(name: open.contains(n) ? "chevron.up" : "chevron.down", size: 9)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(ink("primary"))
                    }
                    Switch(on: on) { m.setLauncher(path, "enabled", !on) }
                }.padding(14)
                if open.contains(n) { VStack(spacing: 0) { rows(more, path) }.padding(.leading, 16).background(ink("on_surface/0.03")) }
            }
        }
    }
    private var missing: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("The launcher is optional").font(.system(size: 15, weight: .semibold))
                Text("dbar works fully without it. With raymarch installed, you can set it up here, give it the bar's colours and control the bar from it.")
                    .foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                Button("See raymarch") { NSWorkspace.shared.open(URL(string: "https://github.com/SylvanFranklin/raymarch")!) }
            }.padding(18)
        }
    }
}
