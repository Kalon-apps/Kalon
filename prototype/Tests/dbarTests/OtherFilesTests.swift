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

    // MARK: everything the launcher has

    private func leaves(_ table: Table, _ path: [String] = []) -> [[String]] {
        table.flatMap { key, value in (value as? Table).map { leaves($0, path + [key]) } ?? [path + [key]] }
    }
    private func learned() async -> Launcher {
        let launcher = Launcher()
        var done = false
        launcher.learn { done = true }
        _ = await wait(8) { done }
        return launcher
    }
    /// Its own program says what there is, so nothing is missing here, also after an update of the launcher.
    @Test func everySettingCanBeReached() async {
        guard let real, Launcher.program != nil else { return }
        home.write(real, to: "raymarch/config.toml")
        let launcher = await learned()
        #expect(leaves(launcher.start).count > 150)
        let reach = launcher.reach
        let lost = Set(leaves(launcher.start) + leaves(launcher.table)).filter { path in
            !reach.contains { $0 == path || ($0.last == "*" && path.starts(with: $0.dropLast())) }
        }
        #expect(lost.isEmpty, "\(lost.map { $0.joined(separator: ".") }.sorted())")
        #expect(home.text("raymarch/config.toml") == real)  // looking changes nothing
    }
    /// A setting that is not in the file yet shows with the value it has, and can be changed.
    @Test func whatTheFileLeavesOutIsThereToo() async {
        guard Launcher.program != nil else { return }
        home.write("hotkey = \"alt+d\"\n", to: "raymarch/config.toml")
        home.write("")
        let model = SettingsModel(file: home.file)
        var done = false
        model.launcher.learn { done = true }
        _ = await wait(8) { done }
        let found = model.launcher.settings(["extensions", "clipboard"]).first { $0.key == "max_items" }
        #expect(found?.fallback as? Double == 200 && model.launcher.features.contains("clipboard"))
        #expect(await set(model, ["extensions", "clipboard"], "max_items", 50.0))
        #expect(home.text("raymarch/config.toml") == "hotkey = \"alt+d\"\n\n[extensions.clipboard]\nmax_items = 50\n")
    }
    @Test func everyCommandHasANameAndAPlace() async {
        guard Launcher.program != nil else { return }
        home.write("[scripts.hello]\nrun = \"echo hi\"\n[link_groups.work]\nTracker = \"https://example.com\"\n", to: "raymarch/config.toml")
        home.write("--[[raymarch\nname = \"Copy Slug\"\nsymbol = \"link\"\n]]\nreturn 1\n", to: "raymarch/commands/slug.lua")
        let launcher = await learned()
        let all = launcher.commands
        #expect(all.count > 40 && Set(all.map(\.id)).count == all.count && all.allSatisfy { !$0.name.isEmpty })
        func owner(_ id: String) -> String? { all.first { $0.id == id }?.owner }
        #expect(owner("clipboard:history") == "clipboard" && owner("words:dictionary") == "dictionary" && owner("ai:self_modify") == "raymarch")
        #expect(owner("script:hello") == Launcher.yours && owner("work:search") == Launcher.yours && owner("script:lua:slug") == Launcher.yours)
        #expect(all.first { $0.id == "script:lua:slug" }?.name == "Copy Slug")
        for feature in launcher.features { #expect(launcher.about(feature).about.isEmpty == false, "\(feature) has no words of its own") }
    }
    @Test func aCommandIsSwitchedOffHiddenAndNamed() async {
        guard Launcher.program != nil else { return }
        home.write("[commands]\ndisabled = [\"macos:sleep\"]\n", to: "raymarch/config.toml")
        home.write("")
        let model = SettingsModel(file: home.file)
        func text() -> String { home.text("raymarch/config.toml") ?? "" }
        #expect(model.launcher.has("macos:sleep", in: ["commands", "disabled"]))
        model.launcherList(["commands", "disabled"], "macos:ports", true)
        #expect(
            await wait { model.launcher.has("macos:ports", in: ["commands", "disabled"]) && model.launcher.has("macos:sleep", in: ["commands", "disabled"]) })
        model.launcherList(["commands", "disabled"], "macos:sleep", false)
        #expect(await wait { text().contains("disabled = [\"macos:ports\"]") })
        #expect(await set(model, ["aliases", "commands"], "macos:ports", "p"))
        #expect(model.launcher.pairs(["aliases", "commands"]).map { "\($0.name)=\($0.value)" } == ["macos:ports=p"])
    }
}

/// Inside the other one, because both move the launcher's folder: they take turns.
extension TheLauncherFile {
    @Suite(.serialized) @MainActor struct OneListOfExtensions {
        private let home = Home()
        init() {
            Raymarch.home = home.folder.appendingPathComponent("raymarch")
            SettingsList.launcherFile = Project.folder.appendingPathComponent("Resources/launcher.toml")
            home.write("[bar]\nleft = [\"clock\"]\ncenter = []\nright = [\"hello\"]\n")
            home.write("name = \"Hello\"\ndescription = \"Says hello.\"\n", to: "extensions/hello/extension.toml")
            home.write("", to: "extensions/hello/main.lua")
        }
        /// Those for the bar and those for the launcher stand in one list and are switched the same way.
        @Test func barAndLauncherTogether() async {
            home.write("[extensions.clipboard]\nenabled = true\n[scripts.say]\nname = \"Speak\"\nrun = \"say hi\"\n", to: "raymarch/config.toml")
            let model = SettingsModel(file: home.file)
            let list = model.addOns
            #expect(list.map(\.name) == list.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
            #expect(Set(["bar.hello", "launcher.clipboard", "script.say", "shelf"]).isSubset(of: Set(list.map(\.id))))
            #expect(Set(list.map(\.place)) == ["Bar", "Launcher"])
            func one(_ id: String) -> AddOn { model.addOns.first { $0.id == id }! }
            #expect(model.isOn(one("bar.hello")) && model.isOn(one("launcher.clipboard")) && model.isOn(one("script.say")))
            model.turn(one("bar.hello"), on: false)
            #expect(!model.config.widgets.contains("hello") && !model.isOn(one("bar.hello")))
            model.turn(one("launcher.clipboard"), on: false)
            #expect(await wait { !model.isOn(one("launcher.clipboard")) })
            model.turn(one("script.say"), on: false)
            #expect(await wait { !model.isOn(one("script.say")) })
            #expect(home.text("raymarch/config.toml")?.contains("run = \"say hi\"") == true)  // off is not gone
        }
        @Test func withoutTheLauncherOnlyTheBarsShow() {
            #expect(SettingsModel(file: home.file).addOns.allSatisfy { $0.place == "Bar" })
        }
        @Test func searchFindsThem() {
            home.write("[extensions.clipboard]\nenabled = true\nmax_items = 200\n", to: "raymarch/config.toml")
            let model = SettingsModel(file: home.file)
            #expect(model.find("clipboard").jumps.contains { $0.open == "extensions.launcher.clipboard" })
            #expect(model.find("hello").jumps.contains { $0.open == "extensions.bar.hello" })
            #expect(model.find("clipboard items").found.contains { $0.open == "extensions.launcher.clipboard" })
            model.open("extensions.launcher.clipboard")
            #expect(model.page == "extensions" && model.addOn == "launcher.clipboard")
            model.open("extensions")
            #expect(model.addOn == nil)
        }
    }
}
