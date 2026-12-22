import AppKit

/// The launcher's own settings file. It is read again before every change, because the launcher and theme commands write to it too.
final class Launcher {
    private(set) var text = "", table: Table = [:], notes: [String: String] = [:]
    static var file: SettingsFile { SettingsFile(Raymarch.home.appendingPathComponent("config.toml")) }
    static var program: String? {
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.raymarch.Raymarch") ?? URL(fileURLWithPath: "/Applications/Raymarch.app")
        let path = app.appendingPathComponent("Contents/MacOS/raymarch").path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    init() { read() }
    func read() {
        guard let now = try? Self.file.read(), now != text else { return }
        text = now
        table = (try? Toml.parse(now)) ?? [:]
        notes = Self.notes(now)
    }
    /// The first change ever also keeps a spare copy beside the file.
    func write(_ new: String) throws {
        let spare = Raymarch.home.appendingPathComponent("config.toml.before-dbar")
        if !FileManager.default.fileExists(atPath: spare.path) { try Data(text.utf8).write(to: spare, options: .atomic) }
        try Self.file.write(new, over: text)
        read()
    }
    /// Asks the launcher itself whether its file is fine. When it is not installed, nobody objects.
    static func accepts(_ done: @escaping (Bool) -> Void) {
        guard let program else {
            done(true)
            return
        }
        run(status: program, ["--check"], extra: ["XDG_CONFIG_HOME": Raymarch.home.deletingLastPathComponent().path]) { done($0 == 0) }
    }

    /// The explanations written in the file itself: "appearance.width" -> what it says next to it or above it.
    private static func notes(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        var at = ""
        var above: [String] = []
        for l in text.components(separatedBy: "\n") {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#") {
                above.append(t.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))
                continue
            }
            if t.isEmpty {
                above = []
                continue
            }
            var quoted = false
            var cut: String.Index?
            for i in t.indices {
                if t[i] == "\"" {
                    quoted.toggle()
                } else if t[i] == "#", !quoted {
                    cut = i
                    break
                }
            }
            let body = cut.map { String(t[..<$0]) } ?? t
            let side = cut.map { t[t.index(after: $0)...].trimmingCharacters(in: .whitespaces) } ?? ""
            let said = short(side.isEmpty ? above.joined(separator: " ") : side)
            if body.hasPrefix("["), !body.contains("=") {
                at = body.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                if !said.isEmpty { out[at] = said }
            } else if let e = body.firstIndex(of: "=") {
                let k = body[..<e].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
                if !said.isEmpty { out[at.isEmpty ? k : at + "." + k] = said }
            }
            above = []
        }
        return out
    }
    private static func short(_ s: String) -> String {
        s.count <= 170 ? s : String(s.prefix(170)).split(separator: " ").dropLast().joined(separator: " ") + "…"
    }
    static func title(_ k: String) -> String {
        let s = k.replacingOccurrences(of: "[_:]", with: " ", options: .regularExpression)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Settings of a section that have no place of their own above, described by the file itself.
    func rest(_ path: [String]) -> [Setting] {
        let own = Set(SettingsList.launcher.filter { $0.places == [(["launcher"] + path).joined(separator: ".")] }.map(\.key))
        let t = path.isEmpty ? table : table.get(path) as? Table ?? [:]
        return t.keys.sorted().filter { !own.contains($0) && $0 != "enabled" }.compactMap { k in
            let v = t[k]!
            let type: String
            switch v {
            case is Bool: type = "switch"
            case is Double: type = "amount"
            case let s as String: type = s.hasPrefix("#") && Palette.hex(s) != nil ? "hexcolor" : "text"
            case let l as [Any] where l.allSatisfy { $0 is String }: type = "list"
            default: return nil
            }
            return Setting([
                "in": [(["launcher"] + path).joined(separator: ".")] as [Any], "key": k, "name": Self.title(k),
                "help": notes[(path + [k]).joined(separator: ".")] ?? "", "type": type,
            ])
        }
    }
    var features: [String] { (table["extensions"] as? Table ?? [:]).filter { ($0.value as? Table)?["enabled"] is Bool }.keys.sorted() }

    // Colours: the launcher only knows #rrggbb and #rrggbbaa.
    static func hex(_ spec: String?, _ theme: Theme = Skin.theme) -> String {
        guard let spec, spec != "none", !spec.isEmpty, let c = theme.color(spec).usingColorSpace(.sRGB) else { return "#00000000" }
        let v = [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Int(($0 * 255).rounded()) }
        return "#" + (v[3] == 255 ? v.dropLast() : v[...]).map { String(format: "%02x", $0) }.joined()
    }
    /// The plain face of a font family, by the name the launcher expects. Empty means the system font.
    static func face(_ family: String?) -> String {
        let all = family.flatMap { NSFontManager.shared.availableMembers(ofFontFamily: $0) } ?? []
        func odd(_ m: [Any]) -> Int { abs((m[2] as? Int ?? 5) - 5) + ((m[3] as? Int ?? 0) & 3) * 9 }  // far from regular weight, italic or bold
        return all.min { odd($0) < odd($1) }?.first as? String ?? ""
    }
    static func spec(_ hex: String) -> String {
        guard hex.count == 9, let a = UInt8(hex.suffix(2), radix: 16) else { return hex }
        return a == 0 ? "none" : hex.prefix(7) + "/" + TomlEdit.literal((Double(a) / 255 * 100).rounded() / 100)
    }
    static let match = [
        ("background", "surface"), ("foreground", "on_surface"), ("dimmed", "on_surface_variant"), ("accent", "primary"), ("symbols", "on_surface_variant"),
        ("working", "primary"), ("self_modify", "tertiary"), ("finished_agent", "on_surface_variant"), ("blocked_agent", "error"),
        ("selection", "outline_variant"), ("border", "outline"),
    ]
    static let shape: Set = ["corner_radius", "border_width", "glass", "font"]
    /// Gives the launcher the bar's colours, the shape and font of its panels, or both. Writes only when something is different.
    static func paint(_ theme: Theme, _ config: Config) {
        let launcher = Launcher()
        guard launcher.table["appearance"] is Table else { return }
        var text = launcher.text
        func put(_ key: String, _ value: Any) {
            guard let old = launcher.table.get(["appearance", key]), "\(old)".lowercased() != "\(value)" else { return }
            text = TomlEdit.set(text, ["appearance"], key, value)
        }
        let shaped = config.root.get(["launcher", "match_shape"]) as? Bool == true
        if config.root.get(["launcher", "match_colors"]) as? Bool == true {
            for (key, role) in match {
                guard let color = theme.roles[role] ?? theme.roles[role == "outline" ? "outline_variant" : "primary"] else { continue }
                let opacity = shaped && key == "background" ? config.num("panel", "background_opacity") : 1
                put(key, hex(color) + (opacity < 1 ? String(format: "%02x", Int((opacity * 255).rounded())) : ""))
            }
        }
        if shaped {
            put("corner_radius", Double(config.num("panel", "radius")))
            put("border_width", Double(config.num("panel", "border_width")))
            put("glass", config.flag("panel", "blur"))
            let family = config.root.get(["panel", "font"]) as? String ?? config.str("style", "font")
            put("font", ["system", "mono", "rounded"].contains(family) ? "" : face(family))
        }
        if text != launcher.text { try? launcher.write(text) }
    }
    private static func hex(_ c: NSColor) -> String {
        let c = c.usingColorSpace(.sRGB) ?? .black
        return "#" + [c.redComponent, c.greenComponent, c.blueComponent].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
    }
}
extension SettingsList {
    static var launcherFile = Bundle.main.url(forResource: "launcher", withExtension: "toml")
    static let launcher: [Setting] = {
        guard let launcherFile, let text = try? String(contentsOf: launcherFile, encoding: .utf8), let table = try? Toml.parse(text) else { return [] }
        return (table["setting"] as? [Table] ?? []).map(Setting.init)
    }()
}
