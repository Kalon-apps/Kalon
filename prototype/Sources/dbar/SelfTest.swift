import SwiftUI

/// Takes a click even while its window is inactive, so the checks never take the keyboard away from the app in use.
private final class FirstClick<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

/// Quick checks of the parts that edit the user's file. Run with: dbar selftest
enum SelfTest {
    static func run() -> Never {
        var bad = 0
        func check(_ what: String, _ ok: Bool) { print(ok ? "ok    \(what)" : "FAIL  \(what)"); if !ok { bad += 1 } }
        let text = "# top note\n[bar]\nposition = \"top\"   # which edge # really\nleft = [\n  \"clock\", # first\n  \"music\"\n]\n\n[widget.tray.icons]\n\"CC Switch\" = \"a.b\"\n\n[style]\nsize = 13\n"
        func value(_ t: String, _ p: String...) -> Any? { (try? Toml.parse(t))?.get(p) }
        let a = TomlEdit.set(text, ["bar"], "position", "left")
        check("a change keeps its comment", a.contains("position = \"left\"   # which edge # really") && a.contains("# top note"))
        check("only that line changed", zip(a.components(separatedBy: "\n"), text.components(separatedBy: "\n")).filter { $0 != $1 }.count == 1)
        let b = TomlEdit.set(text, ["bar"], "left", ["x", "y"] as [Any])
        check("a list over several lines is replaced", (value(b, "bar", "left") as? [Any])?.count == 2 && value(b, "style", "size") as? Double == 13)
        check("a name with a space", value(TomlEdit.set(text, ["widget", "tray", "icons"], "CC Switch", "z"), "widget", "tray", "icons", "CC Switch") as? String == "z")
        let c = TomlEdit.set(text, ["widget", "workspaces", "focused"], "width", 34.0)
        check("a new section", value(c, "widget", "workspaces", "focused", "width") as? Double == 34)
        check("adding then removing gives back the same settings", value(TomlEdit.set(c, ["widget", "workspaces", "focused"], "width", nil), "style", "size") as? Double == 13)
        let d = TomlEdit.set(text, ["bar"], "gap", 2.5)
        check("a new setting lands in its own section", value(d, "bar", "gap") as? Double == 2.5 && value(d, "widget", "tray", "icons", "gap") == nil)
        check("removing a section", value(TomlEdit.remove(text, ["widget", "tray"]), "widget", "tray", "icons") == nil && value(TomlEdit.remove(text, ["widget", "tray"]), "style", "size") as? Double == 13)
        check("text with quotes, slashes and new lines survives", value(TomlEdit.set(text, ["style"], "font", "a\"b\\c\nd"), "style", "font") as? String == "a\"b\\c\nd")
        check("an inline table in a list", ((value("m = [{ name = \"x\", on = \"y # z\" }]", "m") as? [Any])?.first as? Table)?["on"] as? String == "y # z")
        check("the settings list loads", SettingsList.all.count > 80 && SettingsList.defaults.get(["bar", "thickness"]) as? Double == 32)
        let typo: Table = ["style": ["heigth": 3.0] as Table], conf = Config(user: typo, dir: URL(fileURLWithPath: "/"))
        check("a misspelt name is noticed", SettingsList.unknown(in: typo, config: conf).first?.contains("Did you mean “height”") == true)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("dbar-selftest-\(getpid())"); defer { try? FileManager.default.removeItem(at: tmp) }
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true); let f = tmp.appendingPathComponent("dbar.toml")
        let start = "# mine\n[bar]\nleft = [\"clock\", \"music\"]   # near the corner\ncenter = []\nright = [\"sys\", \"battery\"]\n[group.sys]\nwidgets = [\"volume\", \"wifi\"]\ngap = 3\n"
        try? start.write(to: f, atomically: true, encoding: .utf8)
        let m = SettingsModel(file: f)
        func at(_ s: String) -> String { (m.config.root.get(["bar", s]) as? [Any] ?? []).map { "\($0)" }.joined(separator: " ") }
        func inside(_ g: String) -> String { (m.config.root.get(["group", g, "widgets"]) as? [Any] ?? []).map { "\($0)" }.joined(separator: " ") }
        m.move("w:music", to: .before("w:clock")); check("reorder a widget", at("left") == "music clock")
        m.move("w:clock", to: .inGroup("sys")); check("drop a widget in a group", inside("sys") == "volume wifi clock" && at("left") == "music")
        m.move("w:clock", to: .before("w:wifi")); check("reorder inside a group", inside("sys") == "volume clock wifi")
        m.move("g:sys", to: .end("center")); check("move a whole group", at("center") == "sys" && at("right") == "battery")
        m.move("w:battery", to: .out); check("take a widget out", at("right") == "" && m.available.contains("battery"))
        m.group("music"); check("make a group", at("left") == "group-1" && inside("group-1") == "music")
        m.ungroup("sys"); check("split a group", at("center") == "volume clock wifi" && m.config.root.get(["group", "sys"]) == nil)
        for _ in 0..<7 { m.undo() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        check("undo returns to the exact starting file", (try? String(contentsOf: f, encoding: .utf8)) == start)
        m.set(.widget("clock"), "size", 15.0); m.set(.state("workspaces", "focused"), "radius", 3.0); m.set(.style, "font", "Menlo")
        check("one widget differs, the rest follow", m.config.style("clock", "size") as? Double == 15 && m.config.style("music", "size") as? Double == 13 && m.config.style("music", "font") as? String == "Menlo")
        m.set(.widget("clock"), "size", nil); check("back to the shared value", m.config.style("clock", "size") as? Double == 13)
        m.add("clock"); check("a second clock with its own time zone", m.config.type("clock-1") == "clock" && m.config.widgets.contains("clock-1") && m.problem == nil)
        m.delete("clock-1"); check("delete it again", !m.config.widgets.contains("clock-1") && m.config.user.get(["widget", "clock-1"]) == nil)
        m.set(.style, "background", "primary"); m.set(.widget("volume"), "background", "error"); m.set(.group("sys"), "background_opacity", 0.5)
        check("one widget's background replaces the shared one", m.config.sstr("volume", "background") == "error" && m.config.sstr("clock", "background") == "primary")
        check("inside a group the group's box shows instead", m.config.groupOf["wifi"] == "sys" && m.config.sstr("wifi", "background") == "" && m.config.box("sys", "background_opacity") as? Double == 0.5)
        check("a workspace state keeps its own background", m.config.style("workspaces", "background", "empty") == nil && m.config.style("workspaces", "background", "focused") as? String == "primary")
        if Bundle.main.bundleIdentifier == "dev.dbar.settings" {
            for e in Extension.list(m.store.appendingPathComponent("extensions")) { m.install(e); m.move("w:" + e.id, to: .end("right")) }
            check("install the store's extensions", Extension.list(tmp.appendingPathComponent("extensions")).count == 3 && at("right").hasSuffix("timer system-monitor weather"))
            for l in m.names("looks", "toml") { m.use(look: l) }; for p in m.names("palettes", "json") { m.use(palette: p); check("palette \(p)", Skin.theme.roles.count >= 10) }
        }
        if Bundle.main.bundleIdentifier == "dev.dbar.settings", ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] != nil {
            m.raymarch(true); check("connect raymarch", Raymarch.connected(m.store)); m.raymarch(false); check("disconnect raymarch", !Raymarch.connected(m.store)); m.raymarch(true)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let end = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        check("the file is still valid, with its notes", (try? Toml.parse(end)) != nil && end.contains("# mine") && end.contains("# near the corner") && m.problem == nil)
        // Search
        func first(_ q: String) -> String { let r = m.find(q); return (r.found.first.map { "\($0.place)/\($0.items[0].s.name)" } ?? "") + (r.jumps.first.map { " > \($0.name)" } ?? "") }
        for (q, want) in [("transparency", "Whole bar/Bar opacity"), ("clock format", "Clock/Format"), ("clock color", "Clock/Text colour"), ("bold", "Text and boxes/Text weight"), ("timezone", "Clock/Time zone"), ("thicknes", "Whole bar/Thickness"), ("thikness", "Whole bar/Thickness"), ("dark", "Colours/Light or dark")] { check("search “\(q)” finds \(want) (got \(first(q)))", first(q).hasPrefix(want)) }
        check("search for a page or palette (\(first("position")), \(first("nord")))", m.find("position").jumps.contains { $0.open == "layout" } && m.find("nord").jumps.contains { $0.open == "colors" })
        check("search for nonsense finds nothing", m.find("qqzzxx").found.isEmpty && m.find("qqzzxx").jumps.isEmpty && m.find("  ").found.isEmpty)
        for (o, page) in [("look.panels", "look"), ("widget.clock", "widgets"), ("widget.workspaces.focused", "widgets"), ("colors.wallpaper", "colors")] { m.query = "x"; m.open(o); check("a result opens \(o)", m.page == page && m.query.isEmpty) }
        check("a workspace state result opens its widget", { m.open("widget.workspaces.focused"); return m.widget == "widget.workspaces" }())

        // Apps that follow the wallpaper. Works on text only; the real list is never written here.
        let own = (try? String(contentsOfFile: NSHomeDirectory() + "/.config/matugen/config.toml", encoding: .utf8)) ?? ""
        let sample = "# note\n[config]\n\n[templates.kitty]\noutput_path = \"~/k\"\npost_hook = \"x\"\n[templates.kitty-dark]\noutput_path = \"~/kd\"\n\n# about Claude\n[templates.claude-caelestia]\noutput_path = \"~/c.json\"\n\n[templates.claude-theme-dark]\noutput_path = \"~/t\"\n"
        for (what, s, keep) in [("a sample", sample, "~/c.json"), ("your real list", own, "~/.config/caelestia-claude/colors.json")] where !s.isEmpty {
            let l = ThemedApps.list(s); var all = s; for a in l { all = ThemedApps.set(all, a.name, on: false, keep: keep) }
            check("apps in \(what): switching all \(l.count) off then on gives back the exact file", all != s && l.reduce(all) { ThemedApps.set($0, $1.name, on: true, keep: keep) } == s)
            let one = ThemedApps.set(s, "Kitty", on: false, keep: keep), left = ((try? Toml.parse(one))?["templates"] as? Table)?.keys.sorted() ?? []
            check("apps in \(what): off removes only that app", !left.contains { $0.hasPrefix("kitty") } && left.count == (((try? Toml.parse(s))?["templates"] as? Table)?.keys.filter { !$0.hasPrefix("kitty") }.count ?? -1) && ThemedApps.list(one).first { $0.name == "Kitty" }?.on == false)
            check("apps in \(what): the bar's own colours always stay on", ((try? Toml.parse(all))?["templates"] as? Table)?.count == 1 && all.contains("\n[templates.claude-caelestia]"))
        }

        // Palettes from other people
        let old = Data(##"{"dark":{"mPrimary":"#A7C080","mSurface":"#232A2E","mOnSurface":"#d3c6aa","mSurfaceVariant":"#2D353B","mOutline":"#7A8478","terminal":{"normal":{"red":"#e67e80"},"selectionBg":"#445566"}}}"##.utf8)
        let new = Data(##"{"version":2,"dark":{"primary":"#abc","surface":"#111111","on_surface":"#eeeeee","error":"red; rm -rf"},"light":{"primary":"#123456","surface":"#fafafa","on_surface":"#222222"}}"##.utf8)
        let o1 = Palette.read(old)?["dark"] as? [String: String] ?? [:], n1 = Palette.read(new)?["dark"] as? [String: String] ?? [:], n2 = Palette.read(new)?["light"] as? [String: String] ?? [:]
        check("a palette in Noctalia's old format", o1["primary"] == "#a7c080" && o1["surface_container"] == "#2d353b" && o1["outline_variant"] == "#7a8478" && o1["terminal_normal_red"] == "#e67e80" && o1["terminal_selection_bg"] == "#445566")
        check("a palette in the new format, with light and dark", n1["primary"] == "#aabbcc" && n2["primary"] == "#123456" && n1.count >= 70)
        check("a palette can only hold colours", n1["error"] == "#ffb4ab" && n1.values.allSatisfy { Palette.hex($0) == $0 })
        check("other files are refused", Palette.read(Data("{}".utf8)) == nil && Palette.read(Data("hello".utf8)) == nil)
        let p1 = m.add(palette: old, named: "../../My Theme"), p2 = m.add(palette: new, named: "My Theme")
        check("imported palettes stay in their folder and never replace each other (\(p1 ?? "-"), \(p2 ?? "-"))", p1 == "My Theme" && p2 == "My Theme 2" && FileManager.default.fileExists(atPath: m.dir.appendingPathComponent("palettes/My Theme.json").path) && m.config.str("theme", "source") == "My Theme 2")
        m.use(palette: "wallpaper")

        // The launcher's file. Only with a temporary settings folder, so your own is never touched.
        if ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] != nil, Raymarch.installed {
            let before = m.launcher.text, was = m.launcher.table; func at(_ p: String...) -> Any? { m.launcher.table.get(p) }
            check("launcher: \(m.launcher.features.count) features, \(m.launcher.rest(["keybinds"]).count) keys, \(m.launcher.notes.count) explanations found", m.launcher.features.count > 10 && m.launcher.rest(["keybinds"]).count > 10)
            let t0 = Date(); check("launcher: a change is saved and accepted", m.setLauncher(["appearance"], "corner_radius", 14.0) && at("appearance", "corner_radius") as? Double == 14); print("      took \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
            check("launcher: only that line changed", zip(before.components(separatedBy: "\n"), m.launcher.text.components(separatedBy: "\n")).filter { $0 != $1 }.count == 1)
            m.undo(); check("launcher: undo gives back the exact file", m.launcher.text == before)
            check("launcher: a setting above the first section", m.setLauncher([], "hotkey", "alt+space") && at("hotkey") as? String == "alt+space"); m.undo()
            let bad = m.setLauncher([], "hotkey", "banana+nothing"); check("launcher: a wrong value is refused and put back", !bad && m.launcher.text == before && m.note != nil)
            m.setLauncher(["extensions", "calculator"], "enabled", false); check("launcher: a feature can be switched off", at("extensions", "calculator", "enabled") as? Bool == false); m.undo()
            Launcher.paint(Skin.theme); m.launcher.read(); check("launcher: takes the bar's colours, keeps the rest", at("appearance", "accent") as? String == Launcher.hex("primary") && TomlEdit.literal(at("search", "paths") ?? "") == TomlEdit.literal(was.get(["search", "paths"]) ?? "-") && Launcher.accepts() == true)
            check("launcher: a spare copy of your file was kept", (try? String(contentsOf: Raymarch.home.appendingPathComponent("config.toml.before-dbar"), encoding: .utf8)) == before)
            check("search finds launcher settings (got \(first("launcher width")))", first("launcher width").hasPrefix("Launcher/Width"))
        }
        check("see-through colours survive the trip to the launcher", Launcher.spec("#11223380") == "#112233/0.5" && Launcher.hex("#112233/0.5") == "#11223380" && Launcher.hex("none") == "#00000000")

        // Sliders: a drag of 40 small steps, sent to a real slider in an invisible window off the screen.
        func drag<V: View>(_ v: V, pause: Double = 0) {
            NSApplication.shared.setActivationPolicy(.accessory); NSApp.finishLaunching()
            let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = FirstClick(rootView: v.frame(width: 300, height: 40)); w.isReleasedWhenClosed = false; w.alphaValue = 0; w.orderFrontRegardless(); w.contentView!.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); defer { w.close() }
            func send(_ k: NSEvent.EventType, _ x: Double) { w.sendEvent(NSEvent.mouseEvent(with: k, location: NSPoint(x: x, y: 20), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!); RunLoop.main.run(until: Date().addingTimeInterval(0.008)) }
            send(.leftMouseDown, 60); for i in 1...40 { send(.leftMouseDragged, 60 + Double(i) * 2) }
            if pause > 0 { RunLoop.main.run(until: Date().addingTimeInterval(pause)) }
            held = puts; send(.leftMouseUp, 140); RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        var puts = 0, held = 0, last = 0.0
        drag(Slide(value: 0) { _ in puts += 1 }); check("a panel slider stays live (\(puts) changes)", puts > 20)
        puts = 0; drag(Slide(value: 0, live: false, rest: 1) { puts += 1; last = $0 }); check("a settings slider changes the bar once, on release (\(puts) change)", held == 0 && puts == 1 && abs(last - 140.0 / 300) < 0.02)
        puts = 0; drag(Slide(value: 0, live: false, rest: 1) { puts += 1; last = $0 }, pause: 1.2); check("holding still for a second shows it early", held == 1 && abs(last - 140.0 / 300) < 0.02)
        let size = SettingsList.all.first { $0.key == "background_opacity" }!; puts = 0
        drag(NumberControl(value: 1.0, s: size) { _ in puts += 1 }); check("the real opacity control saves once per drag (\(puts) change)", held == 0 && puts == 1)
        try? FileManager.default.removeItem(at: tmp)
        print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
    }
}
