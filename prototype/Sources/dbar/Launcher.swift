import SwiftUI

/// The launcher's own settings file. It is read again before every change, because the launcher and theme commands write to it too.
final class Launcher {
    private(set) var text = "", table: Table = [:], notes: [String: String] = [:]
    static var file: URL { Raymarch.home.appendingPathComponent("config.toml") }
    static var program: String? {
        (NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.raymarch.Raymarch") ?? URL(fileURLWithPath: "/Applications/Raymarch.app")).appendingPathComponent("Contents/MacOS/raymarch").path
    }
    init() { read() }
    func read() {
        let now = (try? String(contentsOf: Self.file, encoding: .utf8)) ?? ""; guard now != text else { return }
        text = now; table = (try? Toml.parse(now)) ?? [:]; notes = Self.notes(now)
    }
    /// Written in place, so a link to a dotfiles folder stays a link.
    func write(_ new: String) -> Bool {
        let spare = Raymarch.home.appendingPathComponent("config.toml.before-dbar")
        do { if !FileManager.default.fileExists(atPath: spare.path) { try text.write(to: spare, atomically: true, encoding: .utf8) }; try new.write(to: Self.file, atomically: false, encoding: .utf8) } catch { return false }
        read(); return true
    }
    /// Asks the launcher itself whether its file is fine. nil when it is not installed.
    static func accepts() -> Bool? {
        guard let program, FileManager.default.isExecutableFile(atPath: program) else { return nil }
        let p = Process(); p.executableURL = URL(fileURLWithPath: program); p.arguments = ["--check"]; p.environment = LineProcess.environment; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let stop = DispatchWorkItem { p.terminate() }; DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: stop); p.waitUntilExit(); stop.cancel(); return p.terminationStatus == 0
    }

    /// The explanations written in the file itself: "appearance.width" -> what it says next to it or above it.
    private static func notes(_ text: String) -> [String: String] {
        var out: [String: String] = [:], at = "", above: [String] = []
        for l in text.components(separatedBy: "\n") {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#") { above.append(t.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)); continue }
            if t.isEmpty { above = []; continue }
            var quoted = false, cut: String.Index?; for i in t.indices { if t[i] == "\"" { quoted.toggle() } else if t[i] == "#", !quoted { cut = i; break } }
            let body = cut.map { String(t[..<$0]) } ?? t, side = cut.map { t[t.index(after: $0)...].trimmingCharacters(in: .whitespaces) } ?? "", said = short(side.isEmpty ? above.joined(separator: " ") : side)
            if body.hasPrefix("["), !body.contains("=") { at = body.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")); if !said.isEmpty { out[at] = said } }
            else if let e = body.firstIndex(of: "=") { let k = body[..<e].trimmingCharacters(in: CharacterSet(charactersIn: " \"")); if !said.isEmpty { out[at.isEmpty ? k : at + "." + k] = said } }
            above = []
        }
        return out
    }
    private static func short(_ s: String) -> String { s.count <= 170 ? s : String(s.prefix(170)).split(separator: " ").dropLast().joined(separator: " ") + "…" }
    static func title(_ k: String) -> String { let s = k.replacingOccurrences(of: "[_:]", with: " ", options: .regularExpression); return s.prefix(1).uppercased() + s.dropFirst() }

    /// Settings of a section that have no place of their own above, described by the file itself.
    func rest(_ path: [String]) -> [Setting] {
        let own = Set(SettingsList.launcher.filter { $0.places == [(["launcher"] + path).joined(separator: ".")] }.map(\.key)), t = path.isEmpty ? table : table.get(path) as? Table ?? [:]
        return t.keys.sorted().filter { !own.contains($0) && $0 != "enabled" }.compactMap { k in
            let v = t[k]!, type: String
            switch v { case is Bool: type = "switch"; case is Double: type = "amount"; case let s as String: type = s.hasPrefix("#") && Palette.hex(s) != nil ? "hexcolor" : "text"; case let l as [Any] where l.allSatisfy { $0 is String }: type = "list"; default: return nil }
            return Setting(["in": [(["launcher"] + path).joined(separator: ".")] as [Any], "key": k, "name": Self.title(k), "help": notes[(path + [k]).joined(separator: ".")] ?? "", "type": type])
        }
    }
    var features: [String] { (table["extensions"] as? Table ?? [:]).filter { ($0.value as? Table)?["enabled"] is Bool }.keys.sorted() }

    // Colours: the launcher only knows #rrggbb and #rrggbbaa.
    static func hex(_ spec: String?) -> String {
        guard let spec, spec != "none", !spec.isEmpty, let c = Skin.theme.color(spec).usingColorSpace(.sRGB) else { return "#00000000" }
        let v = [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Int(($0 * 255).rounded()) }
        return "#" + (v[3] == 255 ? v.dropLast() : v[...]).map { String(format: "%02x", $0) }.joined()
    }
    /// The plain face of a font family, by the name the launcher expects. Empty means the system font.
    static func face(_ family: String?) -> String {
        let all = family.flatMap { NSFontManager.shared.availableMembers(ofFontFamily: $0) } ?? []
        func odd(_ m: [Any]) -> Int { abs((m[2] as? Int ?? 5) - 5) + ((m[3] as? Int ?? 0) & 3) * 9 }      // far from regular weight, italic or bold
        return all.min { odd($0) < odd($1) }?.first as? String ?? ""
    }
    static func spec(_ hex: String) -> String { guard hex.count == 9, let a = UInt8(hex.suffix(2), radix: 16) else { return hex }; return a == 0 ? "none" : hex.prefix(7) + "/" + TomlEdit.literal((Double(a) / 255 * 100).rounded() / 100) }
    static let match = [("background", "surface"), ("foreground", "on_surface"), ("dimmed", "on_surface_variant"), ("accent", "primary"), ("symbols", "on_surface_variant"), ("working", "primary"), ("self_modify", "tertiary"), ("finished_agent", "on_surface_variant"), ("blocked_agent", "error"), ("selection", "outline_variant"), ("border", "outline")]
    /// Gives the launcher the bar's colours. Writes only when something is different.
    static func paint(_ theme: Theme) {
        let l = Launcher(); guard l.table["appearance"] is Table else { return }
        var new = l.text
        for (k, role) in match { guard let c = theme.roles[role] ?? theme.roles[role == "outline" ? "outline_variant" : "primary"], let old = l.table.get(["appearance", k]) as? String else { continue }
            let h = hex(c); if h != old.lowercased() { new = TomlEdit.set(new, ["appearance"], k, h) } }
        if new != l.text, (try? Toml.parse(new)) != nil { _ = l.write(new) }
    }
    private static func hex(_ c: NSColor) -> String { let c = c.usingColorSpace(.sRGB) ?? .black; return "#" + [c.redComponent, c.greenComponent, c.blueComponent].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined() }
}
extension SettingsList {
    static let launcher: [Setting] = Bundle.main.url(forResource: "launcher", withExtension: "toml").flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap { try? Toml.parse($0)["setting"] as? [Table] }?.map(Setting.init) ?? []
}

extension SettingsModel {
    /// One change to the launcher's file. If the launcher does not accept it, the old value comes back.
    @discardableResult func setLauncher(_ path: [String], _ key: String, _ value: Any?, undoing: Bool = false) -> Bool {
        launcher.read(); let before = launcher.table.get(path + [key]), old = launcher.text, new = TomlEdit.set(old, path, key, value)
        guard !old.isEmpty, new != old, (try? Toml.parse(new)) != nil else { return false }
        guard launcher.write(new) else { note = "Could not save the launcher's settings."; return false }
        objectWillChange.send()
        if Launcher.accepts() == false { _ = launcher.write(old); note = "The launcher did not accept that, so nothing was changed."; return false }
        if !undoing { remember(.launcher(path, key, before)) }
        return true
    }
}

/// Click, then press the keys. Escape leaves it as it was; Delete clears it.
struct ShortcutControl: View {
    let value: String, put: (String) -> Void
    @State private var listening: Any?
    private static let named: [UInt16: String] = [36: "return", 48: "tab", 49: "space", 123: "left", 124: "right", 125: "down", 126: "up", 122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5", 97: "f6", 98: "f7", 100: "f8", 101: "f9", 109: "f10", 103: "f11", 111: "f12"]
    static func combo(_ e: NSEvent) -> String? {
        let f = e.modifierFlags, name = named[e.keyCode] ?? e.characters(byApplyingModifiers: [])?.lowercased() ?? "", mods = [(NSEvent.ModifierFlags.cmd, "cmd"), (.control, "ctrl"), (.option, "alt"), (.shift, "shift")].filter { f.contains($0.0) }.map(\.1)
        guard !name.isEmpty, name.first != " ", !mods.filter({ $0 != "shift" }).isEmpty || name.range(of: "^f[0-9]+$", options: .regularExpression) != nil else { return nil }
        return (mods + [name]).joined(separator: "+")
    }
    static func show(_ s: String) -> String {
        s.split(separator: "+", omittingEmptySubsequences: true).map { ["cmd": "⌘", "ctrl": "⌃", "alt": "⌥", "opt": "⌥", "option": "⌥", "shift": "⇧", "return": "↩", "tab": "⇥", "left": "←", "right": "→", "up": "↑", "down": "↓", "space": "Space"][String($0)] ?? $0.uppercased() }.joined(separator: " ")
    }
    private func stop() { if let l = listening { NSEvent.removeMonitor(l) }; listening = nil }
    var body: some View {
        Button { if listening != nil { stop(); return }
            listening = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                if e.keyCode == 53 { stop() } else if e.keyCode == 51 { put(""); stop() } else if let c = Self.combo(e) { put(c); stop() } else { NSSound.beep() }; return nil
            }
        } label: { Text(listening != nil ? "Press the keys…" : value.isEmpty ? "None" : Self.show(value)).fontWeight(.medium).frame(width: 130, height: 28).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ink(listening != nil ? "primary" : "none"), lineWidth: 1.5)).contentShape(Rectangle()) }
            .buttonStyle(.plain).help("Click, then press the keys. Delete clears it.").onDisappear(perform: stop)
    }
}
private extension NSEvent.ModifierFlags { static let cmd = NSEvent.ModifierFlags.command }

struct LauncherPage: View {
    @ObservedObject var m: SettingsModel; @State private var open: Set<String> = []; @AppStorage("everything") private var everything = false
    var body: some View {
        if !Raymarch.installed { missing } else {
            let on = Raymarch.connected(m.store), match = m.config.root.get(["launcher", "match_colors"]) as? Bool ?? false
            Card(title: "The bar and the launcher together") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) { Text("Bar commands in the launcher"); Text("Settings, position, look, colours, hide and control center.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")) }
                    Spacer(); Switch(on: on) { m.raymarch(!on) }
                }.padding(.leading, 14).padding(.trailing, 48).padding(.vertical, 10)
                line; SettingRow(m: m, s: SettingsList.of("launcher").first { $0.key == "match_colors" }!, t: .pair)
            }
            Segments(options: ["look", "search", "shortcuts", "features"], value: m.launcherPart) { m.launcherPart = $0 }
            switch m.launcherPart {
            case "search": cards([""]); cards(["search"])
            case "shortcuts": shortcuts
            case "features": features
            default: cards(["appearance"], hide: match ? Set(Launcher.match.map(\.0)) : []); if match { Text("The colours follow the bar. Turn that off above to choose them here.").font(.system(size: 12)).foregroundStyle(ink("on_surface_variant")) }
            }
        }
    }
    private var line: some View { Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14) }
    private func rows(_ l: [Setting], _ path: [String]) -> some View { ForEach(Array(l.enumerated()), id: \.element.key) { i, s in if i > 0 { line }; SettingRow(m: m, s: s, t: .launcher(path)).id(path.joined() + s.key) } }
    @ViewBuilder private func cards(_ p: [String], hide: Set<String> = []) -> some View {
        let path = p.filter { !$0.isEmpty }, mine = SettingsList.launcher.filter { $0.places == [(["launcher"] + path).joined(separator: ".")] && !hide.contains($0.key) }, more = m.launcher.rest(path).filter { !hide.contains($0.key) }
        ForEach(mine.map(\.section).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { sec in Card(title: sec) { rows(mine.filter { $0.section == sec }, path) } }
        if !more.isEmpty {
            if everything { Card(title: "Everything else") { rows(more, path) } }
            Button { everything.toggle() } label: { HStack(spacing: 7) { Symbol(name: everything ? "chevron.up" : "chevron.down", size: 10); Text(everything ? "Show fewer settings" : "Show every setting (\(more.count) more)") }.padding(.vertical, 4).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(ink("primary"))
        }
    }
    @ViewBuilder private var shortcuts: some View {
        Card(title: "Open the launcher") { rows(SettingsList.launcher.filter { $0.key == "hotkey" }, []) }
        let keys = (m.launcher.table.get(["hotkeys", "commands"]) as? Table ?? [:]).keys.sorted()
        if !keys.isEmpty { Card(title: "Work anywhere on your Mac") {
            rows(keys.map { k in Setting(["in": ["launcher.hotkeys.commands"] as [Any], "key": k, "name": k.split(separator: ":").last.map { Launcher.title(String($0)) } ?? k, "help": k.split(separator: ":").first.map { Launcher.title(String($0)) } ?? "", "type": "shortcut"]) }, ["hotkeys", "commands"])
            Text("To add one, select a command in the launcher and choose Actions, Set Hotkey.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).padding(14)
        } }
        Card(title: "Inside the launcher") { rows(m.launcher.rest(["keybinds"]), ["keybinds"]) }
    }
    private var features: some View {
        Card { ForEach(Array(m.launcher.features.enumerated()), id: \.element) { i, n in
            let path = ["extensions", n], on = m.launcher.table.get(path + ["enabled"]) as? Bool ?? false, more = m.launcher.rest(path)
            if i > 0 { line }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) { Text(Launcher.title(n)).fontWeight(.medium); if let h = m.launcher.notes["extensions." + n] { Text(h).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true) } }
                Spacer(minLength: 0)
                if !more.isEmpty { Button { if open.contains(n) { open.remove(n) } else { open.insert(n) } } label: { HStack(spacing: 5) { Text("Options"); Symbol(name: open.contains(n) ? "chevron.up" : "chevron.down", size: 9) }.contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(ink("primary")) }
                Switch(on: on) { m.setLauncher(path, "enabled", !on) }
            }.padding(14)
            if open.contains(n) { VStack(spacing: 0) { rows(more, path) }.padding(.leading, 16).background(ink("on_surface/0.03")) }
        } }
    }
    private var missing: some View {
        Card { VStack(alignment: .leading, spacing: 10) {
            Text("The launcher is optional").font(.system(size: 15, weight: .semibold))
            Text("dbar works fully without it. With raymarch installed, you can set it up here, give it the bar's colours and control the bar from it.").foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
            Button("See raymarch") { NSWorkspace.shared.open(URL(string: "https://github.com/SylvanFranklin/raymarch")!) }
        }.padding(18) }
    }
}
