import AppKit
import Testing

@testable import dbar

@MainActor @Suite struct AppsThatFollowTheWallpaper {
    private let sample =
        "# note\n[config]\n\n[templates.kitty]\noutput_path = \"~/k\"\n\n# a hook, after an empty line\npost_hook = \"x\"\n[templates.kitty-dark]\noutput_path = \"~/kd\"\n\n# about Claude\n[templates.claude-caelestia]\noutput_path = \"~/c.json\"\n\n[templates.claude-theme-dark]\noutput_path = \"~/t\"\n"
    private func names(_ text: String) -> [String] { ((try? Toml.parse(text))?["templates"] as? Table)?.keys.sorted() ?? [] }

    @Test func offAndOnGivesBackTheExactFile() {
        var text = sample
        let apps = ThemedApps.list(sample)
        #expect(apps.map(\.name) == ["Claude", "Kitty"])
        for app in apps { text = ThemedApps.set(text, app.name, on: false, keep: "~/c.json") }
        #expect(names(text) == ["claude-caelestia"])  // the bar's own colours always stay on
        #expect(!(((try? Toml.parse(text))?["config"] as? Table)?.keys.contains("post_hook") ?? true), "a line was left behind in another section")
        for app in apps { text = ThemedApps.set(text, app.name, on: true, keep: "~/c.json") }
        #expect(text == sample)
    }
    @Test func offRemovesOnlyThatApp() {
        let text = ThemedApps.set(sample, "Kitty", on: false, keep: "~/c.json")
        #expect(
            names(text) == ["claude-caelestia", "claude-theme-dark"] && ThemedApps.list(text).first { $0.name == "Kitty" }?.on == false
                && text.contains("\n# about Claude\n["))
        let trimmed = text.components(separatedBy: "\n").map { $0.replacingOccurrences(of: " +$", with: "", options: .regularExpression) }.joined(
            separator: "\n")
        #expect(ThemedApps.set(trimmed, "Kitty", on: true, keep: "~/c.json") == sample)  // an editor may remove spaces at the end of lines
    }
    /// Reads the person's real list, when there is one, and writes nothing.
    @Test func theRealListSurvives() {
        guard let own = try? String(contentsOfFile: NSHomeDirectory() + "/.config/matugen/config.toml", encoding: .utf8) else { return }
        let apps = ThemedApps.list(own)
        let keep = "~/.config/caelestia-claude/colors.json"
        var text = own
        for app in apps { text = ThemedApps.set(text, app.name, on: false, keep: keep) }
        #expect((try? Toml.parse(text)) != nil)
        for app in apps { text = ThemedApps.set(text, app.name, on: true, keep: keep) }
        #expect(text == own)
    }
}

@MainActor @Suite struct Palettes {
    private let old = Data(
        ##"{"dark":{"mPrimary":"#A7C080","mSurface":"#232A2E","mOnSurface":"#d3c6aa","mSurfaceVariant":"#2D353B","mOutline":"#7A8478","terminal":{"normal":{"red":"#e67e80"},"selectionBg":"#445566"}}}"##
            .utf8)
    private let new = Data(
        ##"{"version":2,"dark":{"primary":"#abc","surface":"#111111","on_surface":"#eeeeee","error":"red; rm -rf"},"light":{"primary":"#123456","surface":"#fafafa","on_surface":"#222222"}}"##
            .utf8)
    /// Before any wallpaper was read there must be a colour for everything the program asks for.
    @Test(arguments: ["light", "dark"]) func everyRoleHasAColour(_ mode: String) throws {
        let theme = Theme(config: try Home().config("[theme]\nmode = \"\(mode)\"\nsource = \"none there\"\n"))
        for role in ["secondary", "tertiary", "inverse_primary", "outline", "on_error", "surface_variant", "inverse_surface", "primary_container"] {
            #expect(theme.roles[role] != nil, "\(role)")
        }
    }
    @Test func bothOfNoctaliasFormats() {
        let first = Palette.read(old)?["dark"] as? [String: String] ?? [:]
        let dark = Palette.read(new)?["dark"] as? [String: String] ?? [:]
        let light = Palette.read(new)?["light"] as? [String: String] ?? [:]
        #expect(
            first["primary"] == "#a7c080" && first["surface_container"] == "#2d353b" && first["outline_variant"] == "#7a8478"
                && first["terminal_normal_red"] == "#e67e80" && first["terminal_selection_bg"] == "#445566")
        #expect(dark["primary"] == "#aabbcc" && light["primary"] == "#123456" && dark.count >= 70)
        #expect(dark["error"] == "#ffb4ab" && dark.values.allSatisfy { Palette.hex($0) == $0 })  // only colours get through
        #expect(Palette.read(Data("{}".utf8)) == nil && Palette.read(Data("hello".utf8)) == nil)
    }
    @Test func importedOnesStayInTheirFolder() {
        let home = Home("")
        let model = SettingsModel(file: home.file)
        #expect(model.add(palette: old, named: "../../My Theme") == "My Theme" && model.add(palette: new, named: "My Theme") == "My Theme 2")
        #expect(home.text("palettes/My Theme.json") != nil && model.config.str("theme", "source") == "My Theme 2" && model.problem == nil)
    }
}

@Suite(.serialized) @MainActor struct TheLauncherFile {
    /// Works on a copy in a temporary folder. The person's own file is only read.
    private let home = Home(), real = try? String(contentsOfFile: NSHomeDirectory() + "/.config/raymarch/config.toml", encoding: .utf8)
    init() {
        Raymarch.home = home.folder.appendingPathComponent("raymarch")
        SettingsList.launcherFile = Project.folder.appendingPathComponent("Resources/launcher.toml")
    }
    private func set(_ model: SettingsModel, _ path: [String], _ key: String, _ value: Any?) async -> Bool {
        var answer: Bool?
        model.setLauncher(path, key, value) { answer = $0 }
        _ = await wait(8) { answer != nil }
        return answer ?? false
    }
    @Test func changesAndUndo() async {
        guard let real else { return }
        home.write(real, to: "raymarch/config.toml")
        home.write("")
        let model = SettingsModel(file: home.file)
        func text() -> String { home.text("raymarch/config.toml") ?? "" }
        #expect(model.launcher.features.count > 10 && model.launcher.rest(["keybinds"]).count > 10)
        #expect(await set(model, ["appearance"], "corner_radius", 14.0))
        #expect(model.launcher.table.get(["appearance", "corner_radius"]) as? Double == 14)
        #expect(zip(text().components(separatedBy: "\n"), real.components(separatedBy: "\n")).filter { $0 != $1 }.count == 1)
        model.undo()
        #expect(await wait { text() == real })
        #expect(await set(model, [], "hotkey", "alt+space"))
        #expect(model.launcher.table["hotkey"] as? String == "alt+space")
        if Launcher.program != nil {
            let before = text()
            #expect(await !set(model, [], "hotkey", "banana+nothing"))
            #expect(text() == before && model.note != nil)
        }
        #expect(home.text("raymarch/config.toml.before-dbar") == real)
        Launcher.paint(Theme(config: model.config), model.config)
        model.launcher.read()
        #expect(model.launcher.table.get(["appearance", "accent"]) as? String != Launcher.hex("primary", Theme(config: model.config)))  // only when asked
        home.write("[launcher]\nmatch_colors = true\nmatch_shape = true\n[panel]\nradius = 11\nbackground_opacity = 0.5\n")
        model.redraw()
        Launcher.paint(Theme(config: model.config), model.config)
        model.launcher.read()
        #expect(model.launcher.table.get(["appearance", "accent"]) as? String == Launcher.hex("primary", Theme(config: model.config)))
        #expect(model.launcher.table.get(["appearance", "corner_radius"]) as? Double == 11)
        #expect((model.launcher.table.get(["appearance", "background"]) as? String)?.hasSuffix("80") == true)
    }
    @Test func coloursSurviveTheTrip() {
        let theme = Theme(config: Config(user: [:], dir: home.folder))
        #expect(Launcher.spec("#11223380") == "#112233/0.5" && Launcher.hex("#112233/0.5", theme) == "#11223380" && Launcher.hex("none", theme) == "#00000000")
    }
}
