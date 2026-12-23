import AppKit

/// Reads palettes made for Kalon, Noctalia (old and new format) or matugen and fills in the colours they leave out.
enum Palette {
    static let inks = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
    /// The colours that mean something by themselves, such as red for what was removed. The last four are for code in an editor.
    static let named = ["red", "green", "yellow", "blue", "magenta", "cyan", "orange", "pink", "purple", "teal"]

    /// nil when the file is not a palette.
    static func read(_ data: Data) -> Table? {
        guard data.count < 1_000_000, let j = try? JSONSerialization.jsonObject(with: data) as? Table else { return nil }
        let d = side(j["dark"] ?? matugen(j, "dark"), dark: true)
        let l = side(j["light"] ?? matugen(j, "light"), dark: false)
        guard let a = d ?? l, let b = l ?? d else { return nil }
        return ["dark": a, "light": b]
    }
    /// matugen's own list has the sides inside each colour.
    private static func matugen(_ all: Table, _ side: String) -> Table? {
        (all["colors"] as? Table)?.compactMapValues {
            let one = ($0 as? Table)?[side]
            return one as? String ?? (one as? Table)?["color"]
        }
    }
    private static func side(_ v: Any?, dark: Bool) -> [String: String]? {
        guard let t = v as? Table else { return nil }
        var o: [String: String] = [:]
        for (k, v) in t { if let h = hex(v) { o[role(k)] = h } }
        if let x = t["terminal"] as? Table {
            for (k, v) in x { if let h = hex(v) { o["terminal_" + snake(k)] = h } }
            for kind in ["normal", "bright"] {
                for (k, v) in x[kind] as? Table ?? [:] where inks.contains(k) { if let h = hex(v) { o["terminal_\(kind)_\(k)"] = h } }
            }
        }
        guard o["surface"] != nil, o["on_surface"] != nil, o["primary"] != nil else { return nil }
        return complete(o, dark: dark)
    }
    /// The old format writes mOnSurface, and calls two roles by other names.
    private static func role(_ k: String) -> String {
        guard k.first == "m", k.dropFirst().first?.isUppercase == true else { return snake(k) }
        let s = snake(k.dropFirst().prefix(1).lowercased() + k.dropFirst(2))
        return ["surface_variant": "surface_container", "outline": "outline_variant"][s] ?? s
    }
    private static func snake(_ k: String) -> String { k.reduce(into: "") { $0 += $1.isUppercase ? "_" + $1.lowercased() : String($1) } }

    /// Only plain colours get through: #rgb, #rrggbb or #rrggbbaa.
    static func hex(_ v: Any?) -> String? {
        guard let s = v as? String, s.range(of: "^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$", options: .regularExpression) != nil else { return nil }
        let d = s.dropFirst().lowercased()
        return "#" + (d.count == 3 ? d.map { "\($0)\($0)" }.joined() : String(d.prefix(6)))
    }
    private static func rgb(_ h: String) -> [Double] {
        let v = UInt32(h.dropFirst(), radix: 16) ?? 0
        return [v >> 16 & 255, v >> 8 & 255, v & 255].map { Double($0) / 255 }
    }
    static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        "#" + zip(rgb(a), rgb(b)).map { String(format: "%02x", Int((($0 + ($1 - $0) * t) * 255).rounded())) }.joined()
    }
    static func contrast(_ a: String, _ b: String) -> Double {
        func light(_ h: String) -> Double {
            let c = rgb(h).map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        let x = light(a)
        let y = light(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// Every role that bars and app themes ask for, made from the ones that are given.
    static func complete(_ given: [String: String], dark: Bool) -> [String: String] {
        var o = given
        let s = o["surface"]!
        let t = o["on_surface"]!
        let p = o["primary"]!
        func fill(_ k: String, _ v: @autoclosure () -> String) { if o[k] == nil { o[k] = v() } }
        fill("on_surface_variant", mix(t, s, 0.25))
        fill("surface_container", mix(s, t, 0.06))
        let c = o["surface_container"]!
        fill("surface_container_low", mix(s, c, 0.5))
        fill("surface_container_lowest", s)
        fill("surface_container_high", mix(c, t, 0.05))
        fill("surface_container_highest", mix(c, t, 0.1))
        fill("surface_variant", o["surface_container_highest"]!)
        fill("surface_dim", s)
        fill("surface_bright", mix(c, t, 0.15))
        fill("outline_variant", mix(s, t, 0.2))
        fill("outline", mix(o["outline_variant"]!, t, 0.35))
        fill("background", s)
        fill("on_background", t)
        fill("secondary", mix(p, o["on_surface_variant"]!, 0.5))
        fill("tertiary", p)
        fill("error", dark ? "#ffb4ab" : "#ba1a1a")
        for k in ["primary", "secondary", "tertiary", "error"] {
            let v = o[k]!
            fill("on_" + k, contrast(v, s) >= contrast(v, t) ? s : t)
            fill(k + "_container", mix(s, v, 0.28))
            fill("on_\(k)_container", t)
            if k != "error" {
                fill(k + "_fixed", mix(v, "#ffffff", 0.35))
                fill(k + "_fixed_dim", v)
                fill("on_\(k)_fixed", "#111111")
                fill("on_\(k)_fixed_variant", "#333333")
            }
        }
        fill("inverse_surface", t)
        fill("inverse_on_surface", s)
        fill("inverse_primary", mix(p, s, 0.4))
        fill("shadow", "#000000")
        fill("scrim", "#000000")
        fill("hover", o["tertiary_container"]!)
        fill("on_hover", o["on_tertiary_container"]!)
        fill("source_color", p)
        let plain =
            dark
            ? ["black": c, "red": "#e67e80", "green": "#a7c080", "yellow": "#dbbc7f", "blue": "#7fa8d9", "magenta": "#d699b6", "cyan": "#83c0b0", "white": t]
            : ["black": t, "red": "#b3362e", "green": "#4b7a2b", "yellow": "#8a6100", "blue": "#2f64a3", "magenta": "#8f4a86", "cyan": "#22747a", "white": c]
        for k in inks {
            fill("terminal_normal_" + k, given[k] ?? plain[k]!)
            fill("terminal_bright_" + k, mix(o["terminal_normal_" + k]!, t, 0.2))
        }
        let extra =
            dark
            ? ["orange": "#e6a07a", "pink": "#e59ab5", "purple": "#b9a3e3", "teal": "#7cc4b0"]
            : ["orange": "#95501a", "pink": "#a33a66", "purple": "#6a4fb0", "teal": "#1f7566"]
        for k in named {
            fill(k, o["terminal_normal_" + k] ?? extra[k]!)
            let v = o[k]!
            fill("on_" + k, contrast(v, s) >= contrast(v, t) ? s : t)
            fill(k + "_container", mix(s, v, 0.25))
            fill("on_\(k)_container", t)
        }
        fill("terminal_background", s)
        fill("terminal_foreground", t)
        fill("terminal_cursor", t)
        fill("terminal_cursor_text", s)
        fill("terminal_selection_bg", mix(s, p, 0.35))
        fill("terminal_selection_fg", t)
        return o
    }
    /// A safe file name: a palette can never land outside its folder.
    static func title(_ raw: String) -> String {
        let s = String(raw.map { $0.isLetter || $0.isNumber || " -_".contains($0) ? $0 : " " }).split(separator: " ").joined(separator: " ")
        return s.isEmpty ? "Palette" : String(s.prefix(60))
    }
}

extension SettingsModel {
    /// Adds a palette and uses it. The name of one you already have is never taken over.
    @discardableResult func add(palette data: Data, named raw: String) -> String? {
        guard let p = Palette.read(data), let out = JSON.data(p, [.prettyPrinted, .sortedKeys]) else {
            note = "“\(raw)” is not a palette Kalon can read."
            return nil
        }
        let base = Palette.title(raw)
        let have = Set(names("palettes", "json").map { $0.lowercased() } + ["wallpaper"])
        var name = base
        var n = 2
        while have.contains(name.lowercased()) {
            name = "\(base) \(n)"
            n += 1
        }
        let to = dir.appendingPathComponent("palettes/\(name).json")
        do {
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try out.write(to: to, options: .atomic)
        } catch {
            note = "Could not save the palette: \(error.localizedDescription)"
            return nil
        }
        use(palette: name)
        if LauncherCommands.connected(store) { launcherCommands(true) }  // the launcher's list has them too
        return name
    }
    func choosePalette() {
        let o = NSOpenPanel()
        o.allowedContentTypes = [.json]
        o.allowsMultipleSelection = true
        o.message = "Choose a palette made for Kalon or Noctalia"
        guard o.runModal() == .OK else { return }
        for u in o.urls { if let d = try? Data(contentsOf: u) { add(palette: d, named: u.deletingPathExtension().lastPathComponent) } }
    }
}
