import SwiftUI

/// Everything that can be added, for the bar, the control center and the launcher, in one list. The gear of a row opens its own page.
struct ExtensionsPage: View {
    @ObservedObject var m: SettingsModel
    @State private var asking: Extension?
    @AppStorage("extensions.place") private var place = "all"
    var body: some View {
        Group {
            if let one = m.addOns.first(where: { $0.id == m.addOn }) {
                AddOnPage(m: m, one: one) { asking = $0 }.id(one.id)
            } else {
                list
            }
        }.sheet(item: $asking) { e in Consent(m: m, e: e) { asking = nil } }
    }
    @ViewBuilder private var list: some View {
        HStack {
            Segments(options: ["all"] + places, value: places.contains(place) ? place : "all") { place = $0 }
            Spacer()
            Menu("Make your own") {
                Button("An extension for the bar") { create() }
                if LauncherApp.installed { Button("A command for the launcher") { m.newCommand() } }
                Divider()
                Button("Open the folder of the bar's") { show(m.dir.appendingPathComponent("extensions")) }
                if LauncherApp.installed { Button("Open the folder of the launcher's") { show(LauncherCommands.folder) } }
            }.fixedSize()
        }
        Card { rows(m.addOns.filter(fits)) }
        let more = m.moreAddOns.filter(fits)
        if !more.isEmpty { Card(title: "Not installed yet") { rows(more) } }
    }
    private var places: [String] { [SettingsModel.inBar, SettingsModel.inControl] + (LauncherApp.installed ? [SettingsModel.inLauncher] : []) }
    private func fits(_ one: AddOn) -> Bool { !places.contains(place) || m.places(of: one).contains(place) }
    private func rows(_ list: [AddOn]) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { index, one in
            if index > 0 { Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 64) }
            AddOnRow(m: m, one: one) { asking = $0 }
        }
    }
    private func show(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
    private func create() {
        var n = 1
        while FileManager.default.fileExists(atPath: m.dir.appendingPathComponent("extensions/my-widget-\(n)").path) { n += 1 }
        let d = m.dir.appendingPathComponent("extensions/my-widget-\(n)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try?
            "name = \"My widget \(n)\"\nversion = \"0.1.0\"\nauthor = \"you\"\ndescription = \"What it shows.\"\nicon = \"sparkles\"\npermissions = []            # network, commands, files, music, system\nplace = \"bar\"               # where it goes when somebody switches it on: bar or control (the control center)\n\n[[setting]]\nkey = \"greeting\"\nname = \"Greeting\"\ntype = \"text\"                # text, number, switch, choice, color\ndefault = \"Hello\"\n"
            .write(to: d.appendingPathComponent("extension.toml"), atomically: true, encoding: .utf8)
        try?
            "-- Runs once at the start, then every 60 seconds.\nkalon.every(60, function()\n  kalon.show {\n    icon = \"sparkles\",\n    text = kalon.settings.greeting,\n    panel = {\n      { type = \"text\", text = \"The time\", detail = os.date(\"%H:%M\") },\n      { type = \"button\", text = \"Say hi\", action = \"send.hi\" },\n    },\n  }\nend)\n\nkalon.on(\"hi\", function() kalon.show { icon = \"hand.wave.fill\", text = \"Hi!\" } end)\n"
            .write(to: d.appendingPathComponent("main.lua"), atomically: true, encoding: .utf8)
        m.redraw()
        m.show("my-widget-\(n)", inBar: true, inControl: false)
        NSWorkspace.shared.open(d)
    }
}

private struct AddOnIcon: View {
    let name: String
    var size: CGFloat = 38
    var body: some View {
        Mark(name: name, size: size * 0.42).frame(width: size, height: size).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: size / 4))
    }
}
private struct Tag: View {
    let words: String
    var body: some View {
        Text(words).font(.system(size: 10, weight: .medium)).foregroundStyle(ink("on_surface_variant")).padding(.horizontal, 7).frame(height: 17).background(
            ink("on_surface/0.07"), in: Capsule())
    }
}

private struct AddOnRow: View {
    @ObservedObject var m: SettingsModel
    let one: AddOn, ask: (Extension) -> Void
    @State private var over = false
    var body: some View {
        HStack(spacing: 12) {
            AddOnIcon(name: one.icon)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(one.name).fontWeight(.semibold).lineLimit(1)
                    ForEach(m.places(of: one), id: \.self) { Tag(words: $0) }
                }
                Text(one.about).font(.system(size: 12)).foregroundStyle(ink("on_surface_variant")).lineLimit(2)
            }
            Spacer(minLength: 8)
            if case .bar(let ext) = one.kind, !m.isInstalled(ext) {
                Button("Install…") { ask(ext) }
            } else {
                if case .bar(let ext) = one.kind {
                    if ext.missing != nil { Button("Allow…") { ask(ext) } }
                    if let newer = m.update(for: ext) { Button("Update…") { ask(newer) } }
                }
                Button {
                    m.addOn = one.id
                } label: {
                    Symbol(name: "gearshape", size: 14).frame(width: 30, height: 30).background(ink(over ? "on_surface/0.1" : "none"), in: Circle())
                        .contentShape(
                            Circle())
                }.buttonStyle(.plain).onHover { over = $0 }.help("Options of \(one.name)").accessibilityLabel("Options of \(one.name)")
                Switch(on: m.isOn(one), label: one.name) { m.turn(one, on: !m.isOn(one)) }
            }
        }.padding(.horizontal, 14).padding(.vertical, 11)
    }
}

/// One extension: what it is, everything that can be set about it, and the way out.
private struct AddOnPage: View {
    @ObservedObject var m: SettingsModel
    let one: AddOn, ask: (Extension) -> Void
    var body: some View {
        HStack(spacing: 14) {
            AddOnIcon(name: one.icon, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(one.name).font(.system(size: 17, weight: .semibold))
                    ForEach(m.places(of: one), id: \.self) { Tag(words: $0) }
                }
                Text(one.about).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Switch(on: m.isOn(one), label: one.name) { m.turn(one, on: !m.isOn(one)) }.padding(.trailing, 14)
        }
        switch one.kind {
        case .bar(let ext): bar(ext)
        case .shelf: SettingGroups(m: m, groups: m.groups(SettingsList.of("shelf").filter { $0.key != "enabled" }, .shelf))
        case .barCommands: CommandsCard(m: m, title: "Its commands", list: m.launcher.commands.filter { $0.id.hasPrefix(LauncherCommands.ids) })
        case .barSettings: EmptyView()
        case .launcher(let id):
            SettingGroups(m: m, groups: m.groups(m.launcher.settings(["extensions", id]), .launcher(["extensions", id])), title: "Options")
            let commands = m.launcher.commands.filter { $0.owner == id }
            if !commands.isEmpty { CommandsCard(m: m, title: "Its commands", list: commands) }
        case .script(let id):
            SettingGroups(m: m, groups: m.groups(m.launcher.settings(["scripts", id]), .launcher(["scripts", id])), title: "Options")
            CommandsCard(m: m, title: "In the launcher", list: m.launcher.commands.filter { $0.id == "script:" + id })
            Button("Delete this command") { m.deleteCommand(id) }
        case .file(let id, let url):
            CommandsCard(m: m, title: "In the launcher", list: m.launcher.commands.filter { $0.id == "script:lua:" + id })
            Button("Show its file") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }
    private func place(_ name: String, _ about: String, _ on: Bool, _ turn: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(about).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Switch(on: on, label: "Show in the \(name.lowercased())", action: turn)
        }.padding(14)
    }
    @ViewBuilder private func bar(_ ext: Extension) -> some View {
        let inBar = m.isInBar(ext.id), inControl = m.isInControl(ext.id)
        Card(title: "Show in") {
            place(SettingsModel.inBar, "Its icon and words, always in sight.", inBar) { m.show(ext.id, inBar: !inBar, inControl: inControl) }
            Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14)
            place(
                SettingsModel.inControl,
                ext.permissions.contains("recording") ? "A button that opens it. While the screen is recorded, the red dot is in the bar in any case." : "A button that opens it.",
                inControl
            ) { m.show(ext.id, inBar: inBar, inControl: !inControl) }
        }
        SettingGroups(m: m, groups: m.groups(ext.settings, .widget(ext.id)), title: "Options")
        Card(title: "What it may do") {
            VStack(alignment: .leading, spacing: 9) {
                if ext.permissions.isEmpty { Label("Nothing but show things in the bar and the control center.", systemImage: "checkmark.shield") }
                ForEach(ext.permissions, id: \.self) { Label(Extension.explain($0), systemImage: Extension.symbol($0)) }
                Text("macOS blocks everything else. Version \(ext.version), by \(ext.author).").font(.system(size: 11)).foregroundStyle(
                    ink("on_surface_variant"))
            }.padding(14)
        }
        HStack {
            if ext.missing != nil { Button("Allow…") { ask(ext) } }
            if let newer = m.update(for: ext) { Button("Update…") { ask(newer) } }
            if inBar { Button("How it looks in the bar") { m.open("widget." + ext.id) } }
            Button("Remove") {
                m.addOn = nil
                m.remove(ext)
            }
        }
    }
}

/// Before anything new may run, it says what it asks for.
private struct Consent: View {
    @ObservedObject var m: SettingsModel
    let e: Extension, done: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Symbol(name: e.icon, size: 20).frame(width: 44, height: 44).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading) {
                    Text(m.isInstalled(e) ? "Allow \(e.name)?" : m.placed.contains(e.id) ? "Update \(e.name)?" : "Install \(e.name)?").font(
                        .system(size: 16, weight: .semibold))
                    Text("Version \(e.version), by \(e.author)").foregroundStyle(ink("on_surface_variant"))
                }
            }
            if e.permissions.isEmpty {
                Label("It asks for nothing. It can only show things in the bar and the control center.", systemImage: "checkmark.shield")
            } else {
                Text("It asks to:")
                ForEach(e.permissions, id: \.self) {
                    Label(
                        Extension.explain($0),
                        systemImage: Extension.symbol($0))
                }
            }
            Text("macOS blocks anything it did not ask for.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
            HStack {
                Spacer()
                Button("Cancel") { done() }.keyboardShortcut(.cancelAction)
                Button(m.isInstalled(e) ? "Allow" : "Install") {
                    m.accept(e)
                    done()
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 400).foregroundStyle(ink("on_surface")).background(ink("surface"))
    }
}
