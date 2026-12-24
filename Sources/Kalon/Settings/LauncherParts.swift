import SwiftUI

extension Launcher {
    /// One value out of a table of words: a shortcut, a short name, a symbol.
    func word(_ path: [String], _ name: String) -> String { pairs(path).first { $0.name == name }?.value ?? "" }
}

/// A command with its symbol and name, and something to set at the end.
struct CommandRow<End: View>: View {
    let command: Launcher.Command
    @ObservedObject var m: SettingsModel
    /// Says whose command it is, where commands of several extensions stand together.
    let named: Bool
    @ViewBuilder let end: End
    init(_ command: Launcher.Command, _ m: SettingsModel, named: Bool = false, @ViewBuilder end: () -> End) {
        self.command = command
        self.m = m
        self.named = named
        self.end = end()
    }
    var body: some View {
        HStack(spacing: 11) {
            Mark(name: command.symbol, size: 13).frame(width: 22)
            Text(command.name).lineLimit(1)
            if named, command.owner != Launcher.yours, command.owner != Launcher.itself {
                Text(m.launcher.about(command.owner).name).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
            }
            Spacer(minLength: 8)
            end
        }.padding(.horizontal, 14).frame(minHeight: 44)
    }
}
/// A symbol by its name. The launcher also takes an emoji or a few letters.
struct Mark: View {
    let name: String
    var size: CGFloat = 14
    var body: some View {
        if name == "bluetooth" || NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
            Symbol(name: name, size: size)
        } else {
            Text(name == LauncherApp.word ? "◆" : String(name.prefix(2))).font(.system(size: size))
        }
    }
}

/// Commands, each with its keys and a switch, and the rest of what can be set about it behind an arrow.
struct CommandsCard: View {
    @ObservedObject var m: SettingsModel
    let title: String, list: [Launcher.Command]
    @State private var open: String?
    var body: some View {
        Card(title: title) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, command in
                if index > 0 { Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14) }
                let off = m.launcher.has(command.id, in: ["commands", "disabled"])
                CommandRow(command, m) {
                    ShortcutControl(value: m.launcher.word(["hotkeys", "commands"], command.id)) { m.setLauncherWord(["hotkeys", "commands"], command.id, $0) }
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { open = open == command.id ? nil : command.id }
                    } label: {
                        Symbol(name: "chevron.down", size: 10).rotationEffect(.degrees(open == command.id ? 180 : 0)).frame(width: 26, height: 26).contentShape(
                            Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(ink("primary")).help("More about this command").accessibilityLabel("More about \(command.name)")
                    Switch(on: !off, label: command.name) { m.launcherList(["commands", "disabled"], command.id, !off) }
                }.opacity(off ? 0.6 : 1)
                if open == command.id { more(command).padding(.leading, 33).background(ink("on_surface/0.03")) }
            }
        }
    }
    private func more(_ command: Launcher.Command) -> some View {
        VStack(spacing: 0) {
            line("Short name", "Type it to find the command. Several with commas.") {
                Entry(value: m.launcher.word(["aliases", "commands"], command.id), width: 170) { m.setLauncherWord(["aliases", "commands"], command.id, $0) }
            }
            line("Keys while the launcher is open", "") {
                ShortcutControl(value: m.launcher.word(["hotkeys", "launcher"], command.id)) { m.setLauncherWord(["hotkeys", "launcher"], command.id, $0) }
            }
            line("Symbol", "A name from SF Symbols, or an emoji.") {
                Entry(value: m.launcher.word(["commands", "symbols"], command.id), width: 170) { m.setLauncherWord(["commands", "symbols"], command.id, $0) }
            }
            let hidden = m.launcher.has(command.id, in: ["buried", "commands"])
            line("Show it in the main search", "Its keys work either way.") {
                Switch(on: !hidden, label: "Show in the main search") { m.launcherList(["buried", "commands"], command.id, !hidden) }
            }
        }
    }
    private func line(_ name: String, _ help: String, @ViewBuilder _ end: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if !help.isEmpty { Text(help).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")) }
            }
            Spacer(minLength: 8)
            end()
        }.padding(.horizontal, 14).frame(minHeight: 42)
    }
}

/// Names the person chooses, each with a value: short names, links, keys.
struct PairsCard: View {
    @ObservedObject var m: SettingsModel
    let title: String, about: String, path: [String], name: String
    var value = "", keys = false
    /// Closed until somebody asks for it.
    var folds = false
    @State private var newName = ""
    @State private var newValue = ""
    private var id: String { path.joined(separator: "/") }
    var body: some View {
        if folds {
            let open = m.folds[id] ?? false
            Fold(title: title, about: [about], open: open) { m.folds[id] = !open } content: { rows }
        } else {
            Card(title: title) { rows }
        }
    }
    @ViewBuilder private var rows: some View {
        Group {
            Text(about).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).padding(.horizontal, 14).padding(.top, 11)
            ForEach(m.launcher.pairs(path), id: \.name) { pair in
                HStack {
                    Text(pair.name).lineLimit(1)
                    Spacer(minLength: 8)
                    if keys {
                        ShortcutControl(value: pair.value) { m.setLauncherWord(path, pair.name, $0) }
                    } else {
                        Entry(value: pair.value, width: 230) { m.setLauncherWord(path, pair.name, $0) }
                    }
                    Button {
                        m.setLauncher(path, pair.name, nil)
                    } label: {
                        Symbol(name: "minus.circle", size: 13).frame(width: 24, height: 24).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(ink("on_surface_variant")).help("Remove").accessibilityLabel("Remove \(pair.name)")
                }.padding(.horizontal, 14).frame(minHeight: 42)
            }
            HStack {
                field(name, $newName, 150)
                if keys { ShortcutControl(value: newValue) { newValue = $0 } } else { field(value, $newValue, 230) }
                Spacer(minLength: 0)
                Button("Add") {
                    m.setLauncherWord(path, newName, newValue)
                    newName = ""
                    newValue = ""
                }.disabled(newName.isEmpty || newValue.isEmpty)
            }.padding(14)
        }
    }
    private func field(_ hint: String, _ text: Binding<String>, _ width: CGFloat) -> some View {
        TextField(hint, text: text).textFieldStyle(.plain).padding(.horizontal, 9).frame(width: width, height: 28).background(
            ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7))
    }
}

/// Apps the person took out of the search. Without this card nobody would find them again.
struct HiddenCard: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        let apps = m.launcher.list(["buried", "apps"])
        if !apps.isEmpty {
            Card(title: "Apps hidden from the search") {
                ForEach(apps, id: \.self) { app in
                    HStack {
                        Text(app)
                        Spacer()
                        Button("Show again") { m.launcherList(["buried", "apps"], app, false) }
                    }.padding(.horizontal, 14).frame(minHeight: 42)
                }
            }
        }
    }
}
