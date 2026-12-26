import AppKit
import Testing

@testable import Kalon

@MainActor @Suite struct Checking {
    @Test func aWrongValueIsLeftOutAndNamed() throws {
        let home = Home()
        for (wrong, words) in [
            ("[bar]\nthickness = \"32\"", "needs a number"), ("[bar]\nthickness = 99999", "between"), ("[bar]\nposition = \"middle\"", "can be"),
            ("[style]\nforeground = \"#ggg\"", "colour"), ("[bar]\nleft = \"clock\"", "list"), ("[bar]\nblur = 1", "true or false"),
        ] {
            let config = try home.config(wrong)
            #expect(config.problems.count == 1 && config.problems[0].contains(words), "\(wrong): \(config.problems)")
            #expect(config.num("bar", "thickness") == 32 && config.str("bar", "position") == "top")
        }
    }
    /// The file may go past the slider, and the message says how far. Where more makes no sense, such as an opacity over 1, that is the end.
    @Test(arguments: [
        ("bar", "background_opacity", 40.0, "0 and 1"), ("bar", "opacity", 1.5, "0 and 1"), ("style", "background_opacity", 2, "0 and 1"),
        ("style", "opacity", 3, "0 and 1"), ("panel", "background_opacity", -1, "0 and 1"), ("picker", "tint", 1.2, "0 and 1"),
        ("picker", "dim", 3, "0 and 1"), ("widget.battery", "low", 150, "0 and 100"), ("bar", "thickness", 999, "0 and 240"),
        ("style", "offset", 30, "-20 and 20"), ("widget.workspaces", "gap", 999, "0 and 96"),
    ])
    func theMessageSaysTheTrueRange(_ section: String, _ key: String, _ wrong: Double, _ range: String) throws {
        let home = Home()
        func problems(_ value: String) throws -> [String] { try home.config("[\(section)]\n\(key) = \(value)\n").problems }
        #expect(try problems("\(wrong)") == ["“\(key)” in [\(section)] must be between \(range)"])
        if key == "gap" { #expect(try problems("[4, \(wrong)]") + problems("\"4\"") == problems("\(wrong)") + ["“gap” in [widget.workspaces] needs a number, or a list of numbers"]) }
        for end in range.components(separatedBy: " and ") { #expect(try problems(end) == [], "\(end) is still fine") }
    }
    @Test func aShareOrAPercentageEndsWhereItIsWhole() throws {
        #expect(Project.ready)
        for setting in SettingsList.all where setting.type == "number" && setting.key.hasSuffix("opacity") { #expect(setting.most == 1, "\(setting.key)") }
        for name in ["ai-usage", "system-monitor"] {
            let file = Project.store.appendingPathComponent("extensions/\(name)/extension.toml")
            let warn = try (Toml.parse(String(contentsOf: file, encoding: .utf8))["setting"] as? [Table] ?? []).map(Setting.init).first { $0.key == "warn" }
            #expect(warn?.problem(101.0) == "must be between 0 and 100" && warn?.problem(100.0) == nil, "\(name)")
        }
    }
    @Test func aMisspeltNameGetsAHint() throws {
        let config = try Home().config("[style]\nheigth = 3\n[widget.clock]\nformatt = \"x\"\n[colours]\na = 1\n")
        #expect(
            config.problems.contains { $0.contains("Did you mean “height”") } && config.problems.contains { $0.contains("Did you mean “format”") }
                && config.problems.contains { $0.contains("[colours] is not a section") })
    }
    @Test func everyDefaultPassesItsOwnCheck() {
        #expect(Project.ready)
        for setting in SettingsList.all { if let value = setting.fallback { #expect(setting.problem(value) == nil, "\(setting.key) = \(value)") } }
    }
    /// The icons of other apps and the workspaces use a click themselves, so the settings app must not offer to change it.
    @Test func onlyWhatWorksIsOffered() {
        func keys(_ type: String) -> Set<String> { Set(SettingsList.shared(with: type).map(\.key)) }
        #expect(!keys("tray").contains("click") && !keys("tray").contains("right_click") && keys("tray").contains("scroll_up"))
        #expect(!keys("workspaces").contains("click") && keys("workspaces").contains("right_click") && keys("clock").contains("click"))
    }
    @Test func everyStoreLookIsClean() throws {
        let home = Home()
        for file in try FileManager.default.contentsOfDirectory(at: Project.store.appendingPathComponent("looks"), includingPropertiesForKeys: nil) {
            let look = try Toml.parse(String(contentsOf: file, encoding: .utf8))
            #expect(SettingsList.check(look, in: home.folder).problems.isEmpty, "\(file.lastPathComponent)")
            #expect(
                TomlEdit.literal(SettingsList.appearance(look, in: home.folder).withoutEmpties) == TomlEdit.literal(look.withoutEmpties),
                "\(file.lastPathComponent) loses something")
        }
    }
    @Test func aLookCannotRunAnything() throws {
        let home = Home("[bar]\nlook = \"evil\"\n")
        home.write(
            "[bar]\nleft = [\"x\"]\nthickness = 40\n[widget.x]\nrun = \"touch /tmp/x\"\nevery = \"1s\"\n[widget.clock]\nclick = \"open -a Calculator\"\ncolor = \"error\"\n[wallpaper]\ncommand = \"rm\"\n[theme]\nsource = \"../../x\"\n",
            to: "looks/evil.toml")
        let config = try Config(file: SettingsFile(home.file))
        #expect(config.num("bar", "thickness") == 40 && !config.widgets.contains("x"))
        #expect(
            config.root.get(["widget", "x"]) == nil && config.own("clock", "click") == nil && config.str("wallpaper", "command") != "rm"
                && config.str("theme", "source") == "wallpaper")
    }
    @Test(arguments: ["../secret", "a/b", ".hidden", ""]) func namesStayInTheirFolder(_ name: String) throws {
        #expect(Shelf.safe(name) == nil)
        let home = Home()
        home.write("[bar]\nthickness = 50\n", to: "secret.toml")
        #expect(try home.config("[bar]\nlook = \"\(name)\"\n").num("bar", "thickness") == 32)
    }
    @Test func colours() {
        func parts(_ text: String) -> [Int]? {
            Theme.hex(text)?.usingColorSpace(.sRGB).map {
                [$0.redComponent, $0.greenComponent, $0.blueComponent, $0.alphaComponent].map { Int(($0 * 255).rounded()) }
            }
        }
        #expect(parts("#fff") == [255, 255, 255, 255] && parts("#11223380") == [17, 34, 51, 128] && parts("#a7c080") == [167, 192, 128, 255])
        #expect(parts("#12") == nil && parts("#+12345") == nil && parts("red") == nil)
        #expect(
            Theme.isColor("primary/0.5") && Theme.isColor("none") && Theme.isColor("#fff") && !Theme.isColor("/") && !Theme.isColor("primary/2")
                && !Theme.isColor("a/b/c"))
        #expect(Home().file.path.isEmpty == false && Theme(config: Config(user: [:], dir: Home().folder)).color("/").alphaComponent >= 0)  // must not crash
    }
}

@MainActor @Suite(.serialized) struct Editing {
    let home = Home(
        "# mine\n[bar]\nleft = [\"clock\", \"music\"]   # near the corner\ncenter = []\nright = [\"sys\", \"battery\"]\n[group.sys]\nwidgets = [\"volume\", \"wifi\"]\ngap = 3\n"
    )
    private func side(_ model: SettingsModel, _ name: String) -> String { (model.config.root.get(["bar", name]) as? [String] ?? []).joined(separator: " ") }
    private func inside(_ model: SettingsModel, _ group: String) -> String {
        (model.config.root.get(["group", group, "widgets"]) as? [String] ?? []).joined(separator: " ")
    }

    @Test func movingWidgetsAndUndo() {
        let model = SettingsModel(file: home.file)
        let start = home.text()
        model.move("w:music", to: .before("w:clock"))
        #expect(side(model, "left") == "music clock")
        model.move("w:clock", to: .inGroup("sys"))
        #expect(inside(model, "sys") == "volume wifi clock" && side(model, "left") == "music")
        model.move("w:clock", to: .before("w:wifi"))
        #expect(inside(model, "sys") == "volume clock wifi")
        model.move("g:sys", to: .end("center"))
        #expect(side(model, "center") == "sys" && side(model, "right") == "battery")
        model.move("w:battery", to: .out)
        #expect(side(model, "right") == "" && model.available.contains("battery"))
        model.group("music")
        #expect(side(model, "left") == "group-1" && inside(model, "group-1") == "music")
        model.ungroup("sys")
        #expect(side(model, "center") == "volume clock wifi" && model.config.root.get(["group", "sys"]) == nil)
        for _ in 0..<7 { model.undo() }
        #expect(home.text() == start && !model.canUndo)
    }
    @Test func removingAnExtensionTakesItsSettingsAlong() {
        home.write("name = \"Test\"\n[[setting]]\nkey = \"town\"\ntype = \"text\"\n", to: "extensions/one-to-remove/extension.toml")
        home.write("", to: "extensions/one-to-remove/main.lua")
        let model = SettingsModel(file: home.file)
        model.move("w:one-to-remove", to: .end("left"))
        model.set(.widget("one-to-remove"), "town", "Paris")
        #expect(model.problem == nil && home.text()!.contains("Paris"))
        model.remove(Extension.installed("one-to-remove", home.folder)!)
        #expect(model.problem == nil && model.config.problems.isEmpty && !home.text()!.contains("one-to-remove"), "\(home.text() ?? "")")
    }
    @Test func aCommandKeepsItsBackslashes() throws {
        let run = try #require(SettingsList.of("widget.script").first { $0.key == "run" })
        let clock = try #require(SettingsList.of("widget.clock").first { $0.key == "vertical_format" })
        let command = #"awk '{printf "%s\n", $1}' file"#
        #expect(run.typed(run.shown(command)) == command)
        #expect(clock.shown("HH\nmm") == "HH\\nmm" && clock.typed("HH\\nmm") == "HH\nmm")
    }
    @Test func everyLookCanBeChosenBeforeAnyIsInstalled() {
        #expect(Shelf.names("looks", "toml", in: [home.folder, Project.store]).contains("islands"))
    }
    @Test func anUpdatedExtensionCountsAsAChange() throws {
        home.write("name = \"Test\"", to: "extensions/pal/extension.toml")
        home.write("-- one", to: "extensions/pal/main.lua")
        let config = try home.config("[bar]\nleft = [\"pal\"]")
        let before = config.files.map(\.lastPathComponent)
        #expect(before.contains("main.lua") && before.contains("extension.toml"))
        #expect(try !home.config("[bar]\nleft = [\"clock\"]").files.contains { $0.lastPathComponent == "main.lua" })
    }
    @Test func everyWidgetToPickHasANameAndAPicture() {
        #expect(WidgetKinds.ready.count == 16 && Set(["tray", "privacy", "shelf"]).isSubset(of: WidgetKinds.ready))
        let config = SettingsModel(file: home.file).config
        for name in WidgetKinds.ready { #expect(SettingsModel.about(name, config).name != name, "\(name) needs a name in SettingsModel.about") }
    }
    /// The watch on the file hears about the app's own changes too, and drawing the page a second time for them is felt.
    @Test func aChangeOfItsOwnIsDrawnOnce() async throws {
        home.write("[bar]\ngap = 4\n", to: "kalon.toml")
        let model = SettingsModel(file: home.file)
        var drawn = 0
        let count = model.objectWillChange.sink { drawn += 1 }
        model.set(.bar, "gap", 9.0)
        let own = drawn
        try await Task.sleep(for: .milliseconds(900))
        #expect(own > 0 && drawn == own, "\(drawn - own) more")
        home.write("[bar]\ngap = 12\n", to: "kalon.toml")
        #expect(await wait(3) { model.config.num("bar", "gap") == 12 }, "somebody else's change is still heard")
        count.cancel()
    }
    @Test func theMostSpecificSettingWins() {
        let model = SettingsModel(file: home.file)
        model.set(.widget("clock"), "size", 15.0)
        model.set(.style, "font", "Menlo")
        #expect(
            model.config.style("clock", "size") as? Double == 15 && model.config.style("music", "size") as? Double == 13
                && model.config.style("music", "font") as? String == "Menlo")
        model.set(.widget("clock"), "size", nil)
        #expect(model.config.style("clock", "size") as? Double == 13)
        model.set(.style, "background", "primary")
        model.set(.widget("volume"), "background", "error")
        model.set(.group("sys"), "background_opacity", 0.5)
        #expect(model.config.sstr("volume", "background") == "error" && model.config.sstr("clock", "background") == "primary")
        #expect(
            model.config.groupOf["wifi"] == "sys" && model.config.sstr("wifi", "background") == ""
                && model.config.box("sys", "background_opacity") as? Double == 0.5)
        #expect(
            model.config.style("workspaces", "background", "empty") == nil && model.config.style("workspaces", "background", "focused") as? String == "primary")
        #expect(model.problem == nil && home.text()!.contains("# mine") && home.text()!.contains("# near the corner"))
    }
    @Test func aLookShowsAsItIsMeant() throws {
        try FileManager.default.copyItem(at: Project.store.appendingPathComponent("looks"), to: home.folder.appendingPathComponent("looks"))
        let model = SettingsModel(file: home.file)
        model.set(.bar, "thickness", 50.0)
        model.set(.style, "background", "error")
        model.set(.style, "font", "Menlo")
        model.set(.bar, "position", "left")
        let mine = home.text()
        model.use(look: "islands")
        #expect(model.config.num("bar", "thickness") == 38 && model.config.root.get(["style", "background"]) as? String == "surface")
        #expect(model.config.root.get(["style", "font"]) as? String == "Menlo" && model.config.str("bar", "position") == "left" && model.note != nil)
        model.undo()
        #expect(home.text() == mine)
    }
    @Test func addingIsOneStep() {
        let model = SettingsModel(file: home.file)
        let start = home.text()
        model.add("clock")
        #expect(model.config.type("clock-1") == "clock" && model.config.widgets.contains("clock-1") && model.problem == nil)
        model.undo()
        #expect(home.text() == start)
        model.add("clock")
        model.delete("clock-1")
        #expect(!model.config.widgets.contains("clock-1") && model.config.user.get(["widget", "clock-1"]) == nil)
    }
    @Test func editsFromElsewhereAreNeverLost() {
        let model = SettingsModel(file: home.file)
        model.set(.bar, "gap", 5.0)
        home.write(home.text()! + "\n[style]\nsize = 17 # from my editor\n")
        model.set(.bar, "gap", 6.0)
        #expect(home.text()!.contains("size = 17 # from my editor") && model.config.num("bar", "gap") == 6)
        home.write(home.text()! + "weight = \"bold\"\n")
        model.undo()
        #expect(home.text()!.contains("weight = \"bold\""))
    }
    @Test func aFileThatCannotBeReadIsNotEmptied() {
        let model = SettingsModel(file: home.file)
        let odd = Data("# caf".utf8) + [0xE9] + Data("\n[bar]\ngap = 4\n".utf8)
        try! odd.write(to: home.file)
        model.set(.bar, "gap", 9.0)
        #expect(try! Data(contentsOf: home.file) == odd && model.note != nil)
        home.write("[bar\ngap = 4\n")
        model.note = nil
        model.set(.bar, "gap", 9.0)
        #expect(home.text() == "[bar\ngap = 4\n" && model.note != nil)
    }
    @Test func worksWithoutAFolderAndThroughALink() throws {
        let fresh = Home()
        let model = SettingsModel(file: fresh.file)
        model.set(.bar, "gap", 9.0)
        #expect(fresh.text()?.contains("gap = 9") == true)
        let linked = Home()
        linked.write("[bar]\ngap = 1\n", to: "dotfiles/real.toml")
        try FileManager.default.createSymbolicLink(at: linked.file, withDestinationURL: linked.folder.appendingPathComponent("dotfiles/real.toml"))
        SettingsModel(file: linked.file).set(.bar, "gap", 9.0)
        #expect(linked.text("dotfiles/real.toml")?.contains("gap = 9") == true)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: linked.file.path).hasSuffix("real.toml"))
    }
    @Test func aFileThatCannotBeWrittenSaysSo() throws {
        let model = SettingsModel(file: home.file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: home.folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: home.folder.path) }
        model.set(.bar, "gap", 9.0)
        #expect(model.note != nil && model.config.num("bar", "gap") != 9)
    }
}

@MainActor @Suite struct Searching {
    @Test(arguments: [
        ("transparency", "Whole bar/Bar opacity"), ("clock format", "Clock/Format"), ("clock color", "Clock/Text colour"),
        ("bold", "All widgets/Text weight"), ("timezone", "Clock/Time zone"), ("thicknes", "Whole bar/Thickness"), ("thikness", "Whole bar/Thickness"),
        ("dark", "Colours/Light or dark"),
    ])
    func findsSettings(_ words: String, _ wanted: String) {
        let model = SettingsModel(file: Home().file)
        let first = model.find(words).found.first
        #expect((first.map { "\($0.place)/\($0.items[0].s.name)" } ?? "").hasPrefix(wanted))
    }
    /// Names and groups change. The words somebody has got used to still lead there.
    @Test(arguments: [
        ("box opacity", "background_opacity"), ("box colour", "background"), ("box corners", "radius"), ("surface", "background"), ("surface border", "border"),
        ("icons", "icon_size"), ("starting", "start_at_login"), ("pointer over", "hover_background"),
    ])
    func oldWordsStillFindIt(_ words: String, _ key: String) {
        let model = SettingsModel(file: Home().file)
        #expect(model.find(words).found.contains { $0.items.contains { $0.s.key == key } })
    }
    @Test func nonsenseFindsNothing() {
        let model = SettingsModel(file: Home().file)
        for words in ["qqzzxx", "  "] { #expect(model.find(words).found.isEmpty && model.find(words).jumps.isEmpty) }
        #expect(model.find("position").jumps.contains { $0.open == "bar" })
    }
    @Test func resultsOpenTheirPage() {
        let model = SettingsModel(file: Home().file)
        for (place, page) in [
            ("look.panels", "look"), ("widget.clock", "bar"), ("widget.workspaces.focused", "bar"), ("control", "control"), ("nonsense", "bar"),
            ("colors.wallpaper", "colors"),
        ] {
            model.query = "x"
            model.open(place)
            #expect(model.page == page && model.query.isEmpty)
        }
        model.open("widget.workspaces.focused")
        #expect(model.widget == "widget.workspaces")
    }
}

/// An extension's file is a stranger's: no number in it may end the program.
@MainActor @Suite struct OddNumbersInAnExtension {
    @Test(arguments: [("1e20", true), ("-1e20", false), ("2", true), ("1", false)])
    func whatItNeeds(number: String, newer: Bool) throws {
        let home = Home()
        home.write("needs = \(number)\n", to: "odd/extension.toml")
        let found = try #require(Extension(home.folder.appendingPathComponent("odd")))
        #expect((found.needs > Extension.interface) == newer)
    }
    @Test func aMostBelowTheLowestIsNoRange() {
        let setting = Setting(["key": "n", "type": "number", "min": 0.0, "most": -1.0])
        #expect(setting.problem(3.0) == "must be between 0 and 0")
    }
}

@MainActor @Suite struct NewGroupOfLinks {
    @Test func everyNameGivesAGroupOfItsOwn() {
        let taken: Set = ["work", "links"]
        #expect(LauncherPage.groupID("Read later", taken: taken) == "read-later")
        #expect(LauncherPage.groupID("Работа", taken: taken) == "links-2")
        #expect(LauncherPage.groupID("仕事 ", taken: []) == "links")
        #expect(LauncherPage.groupID("Work", taken: taken) == "work-2")  // what the group holds is not written over
    }
}
