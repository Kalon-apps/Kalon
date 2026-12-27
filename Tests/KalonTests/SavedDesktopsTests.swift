import Foundation
import Testing

@testable import Kalon

/// The settings of three programs in folders of their own, and a wallpaper that is only a name.
private final class Desk {
    let home = Home(
        """
        # my settings

        [bar]
        position = "top"  # an edge
        start_at_login = true

        [theme]
        source = "nord"
        mode = "dark"
        apps = ["zed"]

        [launcher]
        match_colors = false
        match_shape = false

        [weather]
        town = "Pune"

        """)
    var picture: URL
    var failing = false
    init() {
        picture = home.folder.appendingPathComponent("one.jpg")
        home.write("1", to: "one.jpg")
        home.write("2", to: "two.jpg")
        home.write("{}", to: "palettes/nord.json")
        home.write("{}", to: "palettes/dracula.json")
        home.write(
            """
            hotkey = "alt+d"
            [appearance]
            width = 640 # in points
            font_size = 19
            background = "#112233"
            [keybinds]
            next = ["down"]
            """, to: "thyra/config.toml")
        home.write(
            """
            [general]
            keys = "vim"
            [look]
            font_size = 14 # points
            [sidebar]
            width = 210
            places = ["home"]
            [keys]
            trash = "x"
            """, to: "theke/config.toml")
    }
    var all: SavedDesktops {
        SavedDesktops(
            SettingsFile(home.file), launcher: SettingsFile(home.folder.appendingPathComponent("thyra/config.toml")),
            files: SettingsFile(home.folder.appendingPathComponent("theke/config.toml")), wallpaper: { [self] in picture },
            hang: { [self] in
                if failing { throw CocoaError(.fileReadUnknown) }
                picture = $0
            })
    }
    func bar(_ path: String...) throws -> Any? { try Toml.parse(home.text() ?? "").get(path) }
    func launcher(_ path: String...) throws -> Any? { try Toml.parse(home.text("thyra/config.toml") ?? "").get(path) }
    func files(_ path: String...) throws -> Any? { try Toml.parse(home.text("theke/config.toml") ?? "").get(path) }
    /// Everything is different from how it began.
    func turnOver() throws {
        try all.settings.put("bar", "position", "left")
        try all.settings.put("theme", "source", "dracula")
        try all.settings.put("theme", "apps", ["kitty"])
        try all.settings.put("weather", "town", "Goa")
        try all.launcher.put("appearance", "width", 900.0)
        try all.launcher.put("appearance", "background", "#ffffff")
        try all.launcher.put("keybinds", "next", ["tab"])
        try all.files.put("look", "font_size", 20.0)
        try all.files.put("look", "corner_radius", 3.0)
        try all.files.put("sidebar", "places", ["trash"])
        try all.files.put("general", "keys", "normal")
        picture = home.folder.appendingPathComponent("two.jpg")
    }
}

@Suite struct DesktopsKeptUnderAName {
    private let desk = Desk()
    private var all: SavedDesktops { desk.all }

    @Test func everythingComesBackAndNothingElseIsTouched() throws {
        try all.save("Work", Set(DesktopPart.allCases))
        #expect(all.names == ["Work"] && all.current == "Work" && all.parts(of: "Work") == Set(DesktopPart.allCases))
        try desk.turnOver()
        #expect(all.current == nil)
        try all.use("Work")
        #expect(desk.picture.lastPathComponent == "one.jpg")
        #expect(try desk.bar("bar", "position") as? String == "top" && desk.bar("theme", "source") as? String == "nord")
        #expect(try desk.launcher("appearance", "width") as? Double == 640 && desk.launcher("appearance", "background") as? String == "#112233")
        #expect(try desk.files("look", "font_size") as? Double == 14 && desk.files("look", "corner_radius") == nil)
        // Shortcuts, places, which apps follow and everything else stays as it is now.
        #expect(try desk.bar("theme", "apps") as? [String] == ["kitty"] && desk.bar("weather", "town") as? String == "Goa")
        #expect(try desk.launcher("keybinds", "next") as? [String] == ["tab"] && desk.files("sidebar", "places") as? [String] == ["trash"])
        #expect(try desk.files("general", "keys") as? String == "normal" && desk.files("keys", "trash") as? String == "x")
        #expect(desk.home.text()?.hasPrefix("# my settings\n") == true && desk.home.text("theke/config.toml")?.contains("# points") == true)
        #expect(all.current == "Work")
    }

    @Test(arguments: DesktopPart.allCases) func onlyWhatWasChosenIsKept(_ part: DesktopPart) throws {
        try all.save("One", [part])
        #expect(all.parts(of: "One") == [part])
        try desk.turnOver()
        try all.use("One")
        #expect((desk.picture.lastPathComponent == "one.jpg") == (part == .wallpaper))
        #expect(try (desk.bar("theme", "source") as? String == "nord") == (part == .colors))
        #expect(try (desk.launcher("appearance", "background") as? String == "#112233") == (part == .colors))
        #expect(try (desk.bar("bar", "position") as? String == "top") == (part == .bar))
        #expect(try (desk.launcher("appearance", "width") as? Double == 640) == (part == .launcher))
        #expect(try (desk.files("look", "font_size") as? Double == 14) == (part == .files))
    }

    @Test func theDesktopBeforeIsKeptSoThatASwitchCanBeTakenBack() throws {
        try all.save("Work", Set(DesktopPart.allCases))
        try desk.turnOver()
        try all.use("Work")
        #expect(all.names == ["Work"] && all.canGoBack)
        try all.goBack()
        #expect(try desk.bar("bar", "position") as? String == "left" && desk.launcher("appearance", "width") as? Double == 900)
        #expect(desk.picture.lastPathComponent == "two.jpg")
        try all.goBack()
        #expect(all.current == "Work")
    }

    @Test func namesPartsAndThrowingAway() throws {
        try all.save("Work", [.bar])
        try all.save("Night", [.colors])
        #expect(throws: SavedDesktops.Problem.taken("Night")) { try all.rename("Work", "Night") }
        #expect(throws: SavedDesktops.Problem.name) { try all.save("a/b", [.bar]) }
        #expect(throws: SavedDesktops.Problem.name) { try all.rename("Work", " ") }
        #expect(throws: SavedDesktops.Problem.nothing) { try all.save("Empty", []) }
        #expect(throws: SavedDesktops.Problem.missing("Gone")) { try all.use("Gone") }
        try all.rename("Work", "work")
        try all.rename("work", "Desk")
        #expect(all.names == ["Desk", "Night"] && all.parts(of: "Desk") == [.bar])
    }

    /// A picture that was deleted is said, and the rest of the desktop comes all the same.
    @Test func aWallpaperThatIsGoneIsSaid() throws {
        try all.save("Work", [.wallpaper, .bar])
        try desk.turnOver()
        try FileManager.default.removeItem(at: desk.home.folder.appendingPathComponent("one.jpg"))
        #expect(throws: SavedDesktops.Problem.picture("one.jpg")) { try all.use("Work") }
        #expect(try desk.bar("bar", "position") as? String == "top" && desk.picture.lastPathComponent == "two.jpg")
    }

    /// With a mistake in one of the files nothing at all changes.
    @Test func aMistakeInOneFileChangesNothing() throws {
        try all.save("Work", Set(DesktopPart.allCases))
        try desk.turnOver()
        desk.home.write("[look\nfont", to: "theke/config.toml")
        let before = desk.home.text()
        #expect(throws: (any Error).self) { try all.use("Work") }
        #expect(desk.home.text() == before && desk.picture.lastPathComponent == "two.jpg")
        #expect(desk.home.text("theke/config.toml") == "[look\nfont")
    }

    @Test func aProgramThatIsNotThereIsNotOffered() throws {
        try FileManager.default.removeItem(at: desk.home.folder.appendingPathComponent("theke"))
        #expect(all.offered == [.wallpaper, .colors, .bar, .launcher])
        try all.save("Work", Set(DesktopPart.allCases))
        #expect(all.parts(of: "Work") == [.wallpaper, .colors, .bar, .launcher])
        try all.use("Work")
        #expect(desk.home.text("theke/config.toml") == nil)
    }

    @Test func goingBackAndForthLeavesTheFilesAsTheyWere() throws {
        try all.save("Work", Set(DesktopPart.allCases))
        try desk.turnOver()
        try all.save("Play", Set(DesktopPart.allCases))
        try all.use("Work")
        try all.use("Play")
        let paths = ["kalon.toml", "thyra/config.toml", "theke/config.toml"]
        let first = paths.map { desk.home.text($0) }
        try all.use("Work")
        try all.use("Play")
        #expect(paths.map { desk.home.text($0) } == first)
    }

    @Test func itIsAnActionWithAWordMore() {
        #expect(Actions.isNamed("desktop.use.Work") && !Actions.isNamed("desktop.use.../x") && Actions.isNamed("desktop.back"))
        #expect(BarChange("desktop.Work") == .desktop("Work") && BarChange.desktop("Work").words == "desktop.Work")
    }
}

@Suite struct TheDesktopsPage {
    @Test func aSwitchIsOneStepForUndo() throws {
        let home = Home("[bar]\nposition = \"top\"\n")
        let model = SettingsModel(file: home.file)
        #expect(model.desktops(switching: false) { try $0.save("Work", [.bar]) } && !model.canUndo)
        try SettingsFile(home.file).put("bar", "position", "left")
        #expect(model.desktops { try $0.use("Work") } && model.config.str("bar", "position") == "top")
        model.undo()
        #expect(model.config.str("bar", "position") == "left" && !model.canUndo)
        #expect(!model.desktops { try $0.use("Gone") } && model.note != nil && !model.canUndo)
    }
    @Test func theMenuOfTheBarOpensTheCardForSaving() {
        let model = SettingsModel(file: Home("").file)
        model.open("desktops.save")
        #expect(model.page == "desktops" && model.savingDesktop == "")
        model.open("desktops")
        #expect(model.savingDesktop == nil)
    }
}
