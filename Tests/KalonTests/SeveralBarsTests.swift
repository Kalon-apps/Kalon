import AppKit
import Testing

@testable import Kalon

/// `[bar]` is the main bar, and each `[bars.NAME]` is one more.
@Suite struct SeveralBars {
    private let home = Home()
    private let two = """
        [bar]
        position = "top"
        thickness = 40
        margin = 6
        left = ["clock"]
        center = []
        right = ["volume", "battery"]
        start_at_login = true

        [bars.side]
        position = "left"
        margin = 0
        left = ["workspaces", "clock"]
        """
    private func names(_ config: Config) -> [String] { config.bars.map(\.name) }

    @Test func oneBarIsWhatItWas() throws {
        let config = try home.config("[bar]\nthickness = 40\nleft = [\"clock\"]\n")
        #expect(names(config) == ["main"] && config.problems == [])
        let bar = try #require(config.bars.first)
        #expect(TomlEdit.literal(bar.root) == TomlEdit.literal(config.root) && bar.flag("bar", "enabled"))
        #expect(bar.widgets == config.widgets)
    }
    @Test func whatABarDoesNotSayItTakesFromTheMainOne() throws {
        let config = try home.config(two)
        #expect(config.problems == [] && names(config) == ["main", "side"])
        let side = try #require(config.bar("side"))
        #expect(side.str("bar", "position") == "left" && side.num("bar", "margin") == 0 && side.num("bar", "thickness") == 40)
        #expect(side.num("bar", "gap") == 2, "also from the look and the start values")
        #expect(side.widgets == ["workspaces", "clock"], "the widgets are its own, and only those")
        #expect(config.widgets == ["clock", "volume", "battery"] && config.str("bar", "position") == "top")
        #expect(side.bar("main")?.widgets == config.widgets, "one bar's settings know the others")
        #expect(config.bar("nobody") == nil)
    }
    @Test func theLookReachesEveryBar() throws {
        home.write("[bar]\nthickness = 44\nradius = 9\n", to: "looks/mine.toml")
        let config = try home.config("[bar]\nlook = \"mine\"\nradius = 3\n[bars.side]\nthickness = 30\n")
        let side = try #require(config.bar("side"))
        #expect(config.num("bar", "thickness") == 44 && side.num("bar", "thickness") == 30 && side.num("bar", "radius") == 3)
    }
    /// A dictionary would forget it, and it decides who comes first at an edge.
    @Test func theOrderIsTheOneInTheFile() throws {
        let text = "[bars.zebra]\ngap = 1\n[bar]\ngap = 2\n[bars.mole]\n[bars.ant]\ngap = 3\n"
        #expect(names(Config(user: try Toml(text), dir: home.folder)) == ["main", "zebra", "mole", "ant"])
        let short = "bars.owl.gap = 1\nbars.bee.gap = 1\n"
        #expect(names(Config(user: try Toml(short), dir: home.folder)) == ["main", "owl", "bee"])
        let inline = "bars = { yak = { gap = 1 }, cat = {} }\n"
        #expect(names(Config(user: try Toml(inline), dir: home.folder)) == ["main", "yak", "cat"])
        home.write(text)
        #expect(names(try Config(file: SettingsFile(home.file))) == ["main", "zebra", "mole", "ant"])
    }
    @Test func theMainBarCanBeOffAndTheOthersStay() throws {
        let config = try home.config("[bar]\nenabled = false\nleft = [\"music\"]\n[bars.side]\nleft = [\"clock\"]\n[bars.low]\nenabled = false\nleft = [\"wifi\"]\n")
        #expect(config.problems == [])
        #expect(config.bars.map { "\($0.name) \($0.flag("bar", "enabled"))" } == ["main false", "side true", "low false"])
        #expect(config.inUse == ["clock"], "what is off needs nothing")
    }
    @Test func aWidgetInTwoBarsCountsOnce() throws {
        #expect(try home.config(two).inUse == ["clock", "volume", "battery", "workspaces"])
    }
    /// A widget may be in a group here and on its own there.
    @Test func groupsAreThoseOfTheBar() throws {
        let config = try home.config(
            "[bar]\nleft = [\"sys\"]\ncenter = []\nright = []\n[bars.side]\nleft = [\"clock\"]\n[group.sys]\nwidgets = [\"clock\", \"wifi\"]\nsize = 18\n[style]\nbackground = \"primary\"\n"
        )
        let side = try #require(config.bar("side"))
        #expect(config.groupOf["clock"] == "sys" && side.groupOf["clock"] == nil)
        #expect(config.style("clock", "size") as? Double == 18 && side.style("clock", "size") as? Double == 13)
        #expect(config.sstr("clock", "background") == "" && side.sstr("clock", "background") == "primary")
    }
    @Test(arguments: [
        ("[bars.side]\nthicknes = 3", "“thicknes” in [bars.side] is not a setting. Did you mean “thickness”?"),
        ("[bars.side]\nposition = \"middle\"", "“position” in [bars.side] can be"),
        ("[bars.side]\nstart_at_login = true", "“start_at_login” in [bars.side] is about all bars. It belongs in [bar]"),
        ("[bars.side]\nlook = \"flat\"", "“look” in [bars.side] is about all bars"), ("[bars.side]\nwm_room = true", "about all bars"),
        ("[bars]\nposition = \"left\"", "“position” in [bars] needs the name of a bar around it, as in [bars.side]"),
        ("[bars.main]\ngap = 3", "The bar “main” is the one in [bar]"), ("[bars.\"a/b\"]\ngap = 3", "without “/”"),
        ("[bar.side]\nposition = \"left\"", "[bar.side] is written [bars.side]"), ("[barrs.side]\ngap = 3", "[barrs] is not a section. Did you mean “bars”?"),
        ("[bars.side]\nscreens = 3", "“screens” in [bars.side] needs"), ("[bar]\nscreens = \"mian\"", "Did you mean “main”?"),
    ])
    func mistakesAreNamed(_ text: String, _ words: String) throws {
        let config = try home.config(text)
        #expect(config.problems.count == 1 && config.problems[0].contains(words), "\(config.problems)")
        #expect(config.num("bar", "thickness") == 32 && config.str("bar", "position") == "top" && config.bar("main") != nil)
    }
    @Test(arguments: [
        (#""all""#, [true, true, true]), (#""main""#, [true, false, false]), (#""dell""#, [false, true, false]), (#""Dell U2720Q""#, [false, true, false]),
        (#"["main", "LG"]"#, [true, false, true]), (#"[]"#, [false, false, false]), (#""Beamer""#, [false, false, false]),
    ])
    func aBarKnowsItsScreens(_ value: String, _ wanted: [Bool]) throws {
        let config = try home.config("[bars.side]\nscreens = \(value)\n")
        #expect(config.problems == [])
        let side = try #require(config.bar("side"))
        #expect(["Built-in Retina Display", "Dell U2720Q", "LG HDR 4K"].enumerated().map { side.isOn(screen: $1, isMain: $0 == 0) } == wanted)
    }
}

/// A bar without a screen is not seen, so nobody would find out why.
@MainActor @Suite struct NamesOfScreens {
    private let here = ["Built-in Retina Display", "DELL U2720Q"]
    private func problem(_ names: String...) -> String? { Screens.problem(names, connected: here) }

    @Test(arguments: ["Main", "MAIN", "All", "aLL"]) func largeAndSmallLettersAreTheSame(_ name: String) throws {
        let config = try Home().config("[bar]\nscreens = \"\(name)\"\n")
        #expect(config.problems == [] && config.isOn(screen: "Some screen", isMain: true) && config.isOn(screen: "Some screen", isMain: false) == (name.lowercased() == "all"))
    }
    @Test func aSlipIsSaidAndLeavesTheBarInSight() throws {
        for (typed, meant) in [("alll", "all"), ("al", "all"), ("mian", "main"), ("mai", "main")] {
            let config = try Home().config("[bars.side]\nscreens = \"\(typed)\"\n")
            #expect(config.problems == ["“screens” in [bars.side] has an unknown name. Did you mean “\(meant)”?"])
            #expect(config.bar("side")?.isOn(screen: "Some screen", isMain: true) == true)
        }
        #expect(problem("Retnia")?.contains("“Retina”") == true && problem("DLEL U2720Q")?.contains("“DELL U2720Q”") == true)
    }
    /// Asking AppKit from there ends the program now and then.
    @Test func awayFromTheMainThreadNoScreenIsAskedFor() async {
        #expect(await Task.detached { Screens.connected }.value == [] && Screens.connected.count == NSScreen.screens.count)
    }
    @Test func aScreenThatIsUnpluggedIsNoMistake() {
        #expect(problem("LG") == nil)
        #expect(problem("DELL U2719Q") == nil && problem("Studio Display XDR") == nil && problem("TV") == nil && problem("mian", "Dell") == nil)
    }
    @Test func noScreenAtAll() throws {
        #expect(problem("")?.contains("names no screen") == true && problem(" ") == problem(""))
        #expect(try Home().config("[bar]\nscreens = \"\"\n").problems.count == 1)
        #expect(try Home().config("[bar]\nscreens = []\n").problems == [], "written on purpose")
    }
    /// Written like this nothing of it would count, and nothing would say so.
    @Test(arguments: ["[[bars]]\nposition = \"left\"\n", "bars = 3\n", "[[widget]]\nsize = 3\n", "group = \"system\"\n"])
    func sectionsNeedAName(_ text: String) throws {
        let problems = try Home().config(text).problems
        #expect(problems.count == 1 && problems[0].contains("made of sections with a name each"), "\(problems)")
    }
}
