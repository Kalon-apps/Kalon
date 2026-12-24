import AppKit

/// The launcher's own settings file. It is read again before every change, because the launcher and theme commands write to it too.
final class Launcher {
    private(set) var text = "", table: Table = [:], notes: [String: String] = [:]
    /// What everything is set to when the file says nothing. Empty until the launcher was asked; see learn.
    private(set) var start: Table = [:]
    private var said: [String: String] = [:]
    static var file: SettingsFile { SettingsFile(LauncherApp.file) }

    init() { read() }
    func read() {
        guard let now = try? Self.file.read(), now != text else { return }
        text = now
        table = (try? Toml.parse(now)) ?? [:]
        notes = said.merging(Self.notes(now)) { $1 }
    }
    func begin(with text: String) {
        start = (try? Toml.parse(text)) ?? [:]
        said = Self.notes(text)
        notes = said.merging(notes) { $1 }
    }
    /// The first change ever also keeps a spare copy beside the file.
    func write(_ new: String) throws {
        let spare = LauncherApp.home.appendingPathComponent("config.toml.before-kalon")
        if !FileManager.default.fileExists(atPath: spare.path) { try Data(text.utf8).write(to: spare, options: .atomic) }
        try Self.file.write(new, over: text)
        read()
    }
    /// Asks the launcher itself what is wrong with its file. nil when it is fine, and when the launcher is not installed.
    static func complaint(_ done: @escaping (String?) -> Void) {
        guard let program = LauncherApp.program else {
            done(nil)
            return
        }
        var said = Data()
        run(
            status: program, ["--check"], extra: ["XDG_CONFIG_HOME": LauncherApp.home.deletingLastPathComponent().path], complained: { said += $0 }
        ) { status in
            let lines = String(decoding: said, as: UTF8.self).split(separator: "\n")
            done(status == 0 ? nil : lines.first { $0.hasPrefix(mistake) }.map { String($0.dropFirst(mistake.count)) } ?? "")
        }
    }
    private static let mistake = "config error: "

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
        let short: Set = ["ai", "cli", "ocr", "pdf", "url", "id"]
        let words = s.split(separator: " ").map { short.contains($0.lowercased()) ? $0.uppercased() : String($0) }.joined(separator: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Settings of a section that have no words of our own, described by the launcher's file itself.
    func rest(_ path: [String]) -> [Setting] {
        let place = (["launcher"] + path).joined(separator: ".")
        let own = Set(SettingsList.launcher.filter { $0.places == [place] }.map(\.key))
        let all = section(path)
        // What the list shows has a part of its own. An extension keeps all of its settings together.
        let rows = path.first == "extensions" ? [] : Set(SettingsList.launcherRows.flatMap(\.on))
        return all.keys.sorted().filter {
            !own.contains($0) && !rows.contains(path + [$0]) && knows(path + [$0]) && !($0 == "enabled" && path.first == "extensions")
        }.compactMap { key in
            let type: String
            switch all[key]! {
            case is Bool: type = "switch"
            case is Double: type = "amount"
            case let text as String: type = text.hasPrefix("#") && Palette.hex(text) != nil ? "hexcolor" : "text"
            case let list as [Any] where list.allSatisfy { $0 is String }: type = "list"
            default: return nil
            }
            var setting = Setting([
                "in": [place] as [Any], "key": key, "name": Self.title(key), "help": notes[(path + [key]).joined(separator: ".")] ?? "", "type": type,
            ])
            setting.fallback = start.get(path + [key])
            return setting
        }
    }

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
        ("working", "primary"), ("blocked_agent", "error"),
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
    static let launcherTable: Table =
        launcherFile.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap {
            try? Toml.parse($0.replacingOccurrences(of: "@LAUNCHER@", with: LauncherApp.word))
        } ?? [:]
    static let launcher = (launcherTable["setting"] as? [Table] ?? []).map(Setting.init)
}
