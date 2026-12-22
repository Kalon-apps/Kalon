import SwiftUI

struct ExtensionsPage: View {
    @ObservedObject var m: SettingsModel
    @State private var asking: Extension?
    var body: some View {
        let mine = Extension.list(m.dir.appendingPathComponent("extensions"))
        let have = Set(mine.map(\.id))
        let more = Extension.list(m.store.appendingPathComponent("extensions")).filter { !have.contains($0.id) }
        SettingCards(m: m, list: SettingsList.of("shelf"), t: .shelf, title: "Comes with dbar")
        Card(title: "Installed") {
            ForEach(mine) { e in
                line(e) {
                    if e.missing != nil { Button("Allow…") { asking = e } }
                    if let newer = m.update(for: e) { Button("Update…") { asking = newer } }
                    if !e.settings.isEmpty { Button("Options") { m.open("widget." + e.id) } }
                    Button("Remove") { m.remove(e) }
                    Switch(on: m.config.widgets.contains(e.id)) { m.move("w:" + e.id, to: m.config.widgets.contains(e.id) ? .out : .end("right")) }
                }
            }
            if mine.isEmpty { Text("Nothing yet. Add one from below.").foregroundStyle(ink("on_surface_variant")).padding(16) }
        }
        if !more.isEmpty { Card(title: "Available") { ForEach(more) { e in line(e) { Button("Install…") { asking = e } } } } }
        Card(title: "Make your own") {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    "An extension is a folder with two files: extension.toml says what it is, and main.lua says what it does. Its options appear here by themselves."
                ).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Start a new one") { create() }
                    Button("Open the folder") {
                        try? FileManager.default.createDirectory(at: m.dir.appendingPathComponent("extensions"), withIntermediateDirectories: true)
                        NSWorkspace.shared.open(m.dir.appendingPathComponent("extensions"))
                    }
                }
            }.padding(16)
        }
        .sheet(item: $asking) { e in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Symbol(name: e.icon, size: 20).frame(width: 44, height: 44).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading) {
                        Text(m.isInstalled(e) ? "Allow \(e.name)?" : m.config.widgets.contains(e.id) ? "Update \(e.name)?" : "Install \(e.name)?").font(
                            .system(size: 16, weight: .semibold))
                        Text("Version \(e.version), by \(e.author)").foregroundStyle(ink("on_surface_variant"))
                    }
                }
                if e.permissions.isEmpty {
                    Label("It asks for nothing. It can only show things in the bar.", systemImage: "checkmark.shield")
                } else {
                    Text("It asks to:")
                    ForEach(e.permissions, id: \.self) {
                        Label(
                            Extension.explain($0),
                            systemImage: ["network": "globe", "commands": "terminal", "files": "folder", "music": "music.note", "system": "cpu"][$0]
                                ?? "questionmark")
                    }
                }
                Text("macOS blocks anything it did not ask for.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
                HStack {
                    Spacer()
                    Button("Cancel") { asking = nil }.keyboardShortcut(.cancelAction)
                    Button(m.isInstalled(e) ? "Allow" : "Install") {
                        m.accept(e)
                        asking = nil
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding(22).frame(width: 400).foregroundStyle(ink("on_surface")).background(ink("surface"))
        }
    }
    private func line<C: View>(_ e: Extension, @ViewBuilder _ end: () -> C) -> some View {
        HStack(spacing: 12) {
            Symbol(name: e.icon, size: 16).frame(width: 38, height: 38).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(e.name).fontWeight(.semibold)
                Text(e.about).font(.system(size: 12)).foregroundStyle(ink("on_surface_variant"))
                Text(e.permissions.isEmpty ? "Asks for nothing" : e.permissions.map(Extension.explain).joined(separator: ", ")).font(.system(size: 11))
                    .foregroundStyle(ink("on_surface/0.5"))
            }
            Spacer()
            end()
        }.padding(14)
    }
    private func create() {
        var n = 1
        while FileManager.default.fileExists(atPath: m.dir.appendingPathComponent("extensions/my-widget-\(n)").path) { n += 1 }
        let d = m.dir.appendingPathComponent("extensions/my-widget-\(n)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try?
            "name = \"My widget \(n)\"\nversion = \"0.1.0\"\nauthor = \"you\"\ndescription = \"What it shows.\"\nicon = \"sparkles\"\npermissions = []            # network, commands, files, music, system\n\n[[setting]]\nkey = \"greeting\"\nname = \"Greeting\"\ntype = \"text\"                # text, number, switch, choice, color\ndefault = \"Hello\"\n"
            .write(to: d.appendingPathComponent("extension.toml"), atomically: true, encoding: .utf8)
        try?
            "-- Runs once at the start, then every 60 seconds.\ndbar.every(60, function()\n  dbar.show {\n    icon = \"sparkles\",\n    text = dbar.settings.greeting,\n    panel = {\n      { type = \"text\", text = \"The time\", detail = os.date(\"%H:%M\") },\n      { type = \"button\", text = \"Say hi\", action = \"send.hi\" },\n    },\n  }\nend)\n\ndbar.on(\"hi\", function() dbar.show { icon = \"hand.wave.fill\", text = \"Hi!\" } end)\n"
            .write(to: d.appendingPathComponent("main.lua"), atomically: true, encoding: .utf8)
        m.redraw()
        m.move("w:my-widget-\(n)", to: .end("right"))
        NSWorkspace.shared.open(d)
    }
}
