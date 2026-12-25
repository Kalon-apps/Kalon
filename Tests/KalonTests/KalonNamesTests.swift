import AppKit
import Testing

@testable import Kalon

/// Every app shows the theme under one name, moves there from the old names, and both sides can be read.
extension UsingTheHomeFolder {
    @MainActor @Suite(.serialized) struct OneNameForEveryApp {
        private let home = Home("")
        private let template = Template(
            Data(
                ##"{"dark":{"primary":"#ff8000","surface":"#101010","on_surface":"#eeeeee"},"light":{"primary":"#0000ff","surface":"#ffffff","on_surface":"#111111"}}"##
                    .utf8), isDark: true)!
        private let store = Project.store.appendingPathComponent("themes")
        init() { HomeFolder.path = home.folder.path }
        private func finish() { HomeFolder.path = UsingTheHomeFolder.nowhere }
        private func shipped(_ id: String) throws -> AppTheme {
            let table = try Toml.parse(String(contentsOf: store.appendingPathComponent("apps.toml"), encoding: .utf8))
            return try #require((table[id] as? Table).flatMap { AppTheme(id, $0, folder: store) })
        }
        private func run(_ chosen: [String]) -> [String] { AppThemes.run(chosen, own: home.folder, shipped: store, template: template) }

        @Test func theNameIsWrittenInOnePlace() throws {
            defer { finish() }
            #expect(ThemeName.fill("{name}/{Name} Light") == "kalon/Kalon Light")
            #expect(try template.fill("{{name}} {{ Mode }} {{name_file}}") == "Kalon Dark kalon")
            #expect(try template.side("light").fill("{{mode}} {{colors.surface.default.hex}}") == "light #ffffff")
        }
        @Test func aShippedAppShowsBothNames() throws {
            defer { finish() }
            home.write("theme = old\n", to: ".config/ghostty/config")
            #expect(run(["ghostty"]) == [])
            #expect(home.text(".config/ghostty/themes/Kalon Light")?.contains("ffffff") == true)
            #expect(home.text(".config/ghostty/themes/Kalon Dark")?.contains("101010") == true)
            #expect(home.text(".config/ghostty/config") == "theme = light:Kalon Light,dark:Kalon Dark\n")
            #expect(run([]) == [] && home.text(".config/ghostty/config") == "theme = old\n")
        }
        /// A format of the person's own, from the earlier move, writes the old names.
        private func oldZed(_ setting: String) {
            home.write(
                "[zed]\nname = \"Zed\"\nneeds = \"~/.config/zed\"\nfiles = [{ from = \"zed.json\", to = \"~/.config/zed/themes/matugen.json\" }]\n",
                to: "themes/zed/app.toml")
            home.write(##"{"name":"Matugen","themes":[{"name":"Matugen Dark"},{"name":"Matugen Light"}],"c":"{{colors.primary.default.hex}}"}"##, to: "themes/zed/zed.json")
            home.write(setting, to: ".config/zed/settings.json")
            home.write("old colours", to: ".config/zed/themes/matugen.json")
            home.write(##"{"zed":{"values":[]}}"##, to: "Library/Application Support/Kalon/themed-apps.json")
        }
        private let ours = "{\n  // mine\n  \"theme\": {\n    \"mode\": \"system\",\n    \"light\": \"Matugen Light\",\n    \"dark\": \"Matugen Dark\"\n  },\n  \"tab\": \"Matugen Dark\"\n}\n"

        @Test func theOldNamesMoveOnce() throws {
            defer { finish() }
            oldZed(ours)
            #expect(run(["zed"]) == [])
            #expect(home.text(".config/zed/themes/kalon.json")?.contains("\"Kalon Light\"") == true)
            // Another line of the settings still says an old name, so the old file stays.
            #expect(home.text(".config/zed/themes/matugen.json") == "old colours")
            let settings = try #require(home.text(".config/zed/settings.json"))
            #expect(settings.contains("\"light\": \"Kalon Light\"") && settings.contains("\"dark\": \"Kalon Dark\"") && settings.contains("// mine"))
            #expect(settings.contains("\"tab\": \"Matugen Dark\""), "only the lines that choose the theme")
            let kept = "Library/Application Support/Kalon/before-names/"
            #expect(home.text(kept + ".config/zed/settings.json") == ours && home.text(kept + ".config/zed/themes/matugen.json") == "old colours")
            #expect(home.text(kept + "themes/zed/app.toml")?.contains("matugen.json") == true)
            let files = ["themes/zed/app.toml", "themes/zed/zed.json", ".config/zed/settings.json", ".config/zed/themes/kalon.json"]
            let first = files.map { home.text($0) }
            #expect(run(["zed"]) == [] && files.map { home.text($0) } == first)
        }
        private let kalon = "Library/Application Support/Kalon/"
        private func wasOn(_ id: String) { home.write("{\"\(id)\":{\"values\":[]}}", to: kalon + "themed-apps.json") }
        private func run(_ chosen: [String], telling tell: @escaping (AppTheme) -> Bool) -> [String] {
            AppThemes.run(chosen, own: home.folder, shipped: store, template: template, tell: tell)
        }
        private func mode(_ path: String) -> Int {
            (try? FileManager.default.attributesOfItem(atPath: home.folder.appendingPathComponent(path).path))?[.posixPermissions] as? Int ?? 0
        }
        /// The move happens once. What is chosen later is the person's own choice, whatever it is called.
        @Test func afterTheMoveEveryChoiceStays() throws {
            defer { finish() }
            oldZed(ours)
            #expect(run(["zed"]) == [])
            home.write(ours, to: ".config/zed/settings.json")
            home.write("old again", to: ".config/zed/themes/matugen.json")
            #expect(run(["zed"]) == [] && home.text(".config/zed/settings.json") == ours && home.text(".config/zed/themes/matugen.json") == "old again")
        }
        /// Somebody else's name is only ours where Kalon wrote the file that carries it.
        @Test(arguments: [(#"{"name":"Noctalia Dark"}"#, "Kalon Dark"), ("nothing", "Noctalia Dark")])
        func anotherProjectsNameMovesOnlyFromOurFile(_ file: String, _ after: String) throws {
            defer { finish() }
            home.write(file, to: ".config/zed/themes/kalon.json")
            home.write("{\n  \"theme\": {\n    \"dark\": \"Noctalia Dark\"\n  }\n}\n", to: ".config/zed/settings.json")
            wasOn("zed")
            #expect(run(["zed"]) == [] && home.text(".config/zed/settings.json")?.contains("\"\(after)\"") == true)
        }
        @Test func copiesAreForTheOwnerAloneAndOthersKeepTheirMode() throws {
            defer { finish() }
            oldZed(ours)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: home.folder.appendingPathComponent(".config/zed/settings.json").path)
            #expect(run(["zed"]) == [] && mode(".config/zed/settings.json") == 0o600)
            #expect(mode(kalon + "before-names/.config/zed/settings.json") == 0o600 && mode(kalon + "before-names/.config/zed/themes/matugen.json") == 0o600)
            #expect(mode(kalon + "before-names") == 0o700)
        }
        /// Settings first, then the app is told, and the old file goes last.
        @Test func theAppIsToldAfterItsSettingAndBeforeTheOldFileGoes() throws {
            defer { finish() }
            let ours = ours.replacingOccurrences(of: ",\n  \"tab\": \"Matugen Dark\"", with: "")
            oldZed(ours)
            var seen: [Bool] = []
            #expect(
                run(["zed"]) { _ in
                    seen = [
                        home.text(kalon + "before-names/.config/zed/settings.json") == ours, home.text(".config/zed/themes/kalon.json") != nil,
                        home.text(".config/zed/settings.json")?.contains("Kalon Dark") == true, home.text(".config/zed/themes/matugen.json") != nil,
                    ]
                    return true
                } == [])
            #expect(seen == [true, true, true, true] && home.text(".config/zed/themes/matugen.json") == nil)
        }
        @Test func whatFailsLeavesTheAppAsItWas() throws {
            defer { finish() }
            oldZed(ours)
            let folder = home.folder.appendingPathComponent(".config/zed").path
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)  // its settings cannot be replaced
            let format = home.text("themes/zed/app.toml")
            #expect(!run(["zed"]).isEmpty)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
            #expect(home.text(".config/zed/settings.json") == ours && home.text("themes/zed/app.toml") == format)
            #expect(home.text(".config/zed/themes/matugen.json")?.contains("Matugen") == true, "coloured as before")
            #expect(home.text(".config/zed/themes/kalon.json") == nil)
            #expect(run(["zed"]) == [] && home.text(".config/zed/settings.json")?.contains("Kalon Dark") == true)
        }
        /// A profile that names the theme counts, and is moved like the rest.
        @Test func aProfileThatNamesTheThemeIsFound() throws {
            defer { finish() }
            home.write(
                "[vaultdraw]\nneeds = \"~/.config/vaultdraw\"\nfiles = [{ from = \"v.json\", to = \"~/.config/vaultdraw/themes/Wallpaper.json\" }]\n",
                to: "themes/vaultdraw/app.toml")
            home.write(##"{"name": "Wallpaper"}"##, to: "themes/vaultdraw/v.json")
            home.write("old", to: ".config/vaultdraw/themes/Wallpaper.json")
            home.write("theme = \"One\"\n", to: ".config/vaultdraw/config.toml")
            home.write("theme = \"Wallpaper\"\n", to: ".config/vaultdraw/profiles/work/overrides.toml")
            wasOn("vaultdraw")
            #expect(run(["vaultdraw"]) == [])
            #expect(home.text(".config/vaultdraw/profiles/work/overrides.toml") == "theme = \"Kalon\"\n")
            #expect(home.text(".config/vaultdraw/config.toml") == "theme = \"One\"\n" && home.text(".config/vaultdraw/themes/Wallpaper.json") == nil)
        }
        @Test func whileSomethingStillNamesItTheOldFileStays() throws {
            defer { finish() }
            oldZed("{\n  \"theme\": {\n    \"dark\": \"Matugen Dark\"\n  },\n  \"tab\": \"Matugen Dark\"\n}\n")
            #expect(run(["zed"]) == [] && home.text(".config/zed/themes/matugen.json") == "old colours")
        }
        private func oldSpotify() {
            home.write(
                "[spicetify]\nname = \"Spotify\"\nneeds = \"~/.config/spicetify/Themes/Wallpaper\"\nfiles = [{ from = \"c.ini\", to = \"~/.config/spicetify/Themes/Wallpaper/color.ini\" }]\nrun = 'sh apply.sh'\n",
                to: "themes/spicetify/app.toml")
            home.write("c = 1\n", to: "themes/spicetify/c.ini")
            home.write("spicetify config current_theme Wallpaper\n", to: "themes/spicetify/apply.sh")
            home.write("mine", to: ".config/spicetify/Themes/Wallpaper/user.css")
            home.write("old", to: ".config/spicetify/Themes/Wallpaper/color.ini")
            home.write("current_theme          = Wallpaper\n", to: ".config/spicetify/config-xpui.ini")
            wasOn("spicetify")
        }
        @Test func spotifyStaysColouredThroughTheMove() throws {
            defer { finish() }
            oldSpotify()
            var carried = false
            #expect(
                run(["spicetify"]) { _ in
                    carried = home.text(".config/spicetify/Themes/Kalon/user.css") == "mine"
                    return true
                } == [])
            #expect(carried && home.text(".config/spicetify/Themes/Kalon/color.ini") == "c = 1\n")
            #expect(home.text(".config/spicetify/config-xpui.ini") == "current_theme          = Kalon\n")
            #expect(home.text(".config/spicetify/Themes/Wallpaper/color.ini") == nil && home.text("themes/spicetify/apply.sh")?.contains("$KALON_NAME") == true)
            #expect(AppTheme.all(home.folder, shipped: store).first { $0.id == "spicetify" }?.present == true)
            home.write("edited $KALON_NAME wallpaper", to: "themes/spicetify/apply.sh")
            #expect(run(["spicetify"]) == [] && home.text("themes/spicetify/apply.sh") == "edited $KALON_NAME wallpaper")
        }
        /// Rex keeps what it shows in itself: only its program can move it, and until that worked the old files stay.
        @Test(arguments: [true, false]) func oldRexThemesGoOnlyAfterRexWasTold(_ told: Bool) throws {
            defer { finish() }
            home.write("x", to: ".config/rex/themes/Wallpaper Light")
            home.write(
                "[rex]\nneeds = \"~/.config/rex\"\nfiles = [{ from = \"t\", to = \"~/.config/rex/themes/Wallpaper Light\" }]\nrun = 'sh apply.sh'\n",
                to: "themes/rex/app.toml")
            home.write("c", to: "themes/rex/t")
            wasOn("rex")
            #expect(run(["rex"]) { _ in told } == [] && (home.text(".config/rex/themes/Wallpaper Light") == nil) == told)
        }
        /// Switching off leaves no setting that names a theme which is gone.
        @Test func switchingAMovedAppOffKeepsWhatItsSettingNames() throws {
            defer { finish() }
            oldZed(ours)
            #expect(run(["zed"]) == [] && run([]) == [])
            #expect(home.text(".config/zed/themes/kalon.json")?.contains("Kalon Dark") == true)
            #expect(run(["zed"]) == [] && home.text(".config/zed/themes/kalon.json.before-kalon") == nil)
        }
        @Test func switchingOffGivesBackWhatWasThereBeforeUnderTheNewName() throws {
            defer { finish() }
            oldZed(ours)
            home.write(##"{"themes":[{"name":"Matugen Dark"}]}"##, to: ".config/zed/themes/matugen.json.before-kalon")
            #expect(run(["zed"]) == [] && run([]) == [])
            #expect(home.text(".config/zed/themes/kalon.json") == ##"{"themes":[{"name":"Kalon Dark"}]}"##)
        }
        private func names(in folder: String) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: home.folder.appendingPathComponent(folder).path)) ?? []).sorted()
        }
        /// Zed reads every file in its themes folder, whatever it is called. A copy beside Kalon's theme, with the same
        /// names in it, won over the new colours.
        @Test func nothingSetAsideLiesInTheAppsThemesFolder() throws {
            defer { finish() }
            home.write("{}", to: ".config/zed/settings.json")
            home.write("by hand", to: ".config/zed/themes/kalon.json")
            #expect(run(["zed"]) == [] && names(in: ".config/zed/themes") == ["kalon.json"])
            #expect(home.text(".config/zed/themes/kalon.json")?.contains("Kalon Light") == true)
            #expect(run([]) == [] && home.text(".config/zed/themes/kalon.json") == "by hand" && names(in: ".config/zed/themes") == ["kalon.json"])
        }
        /// Version 0.0.1 left it beside the theme. The next change of colours takes it out of there.
        @Test(arguments: [true, false]) func whatAnEarlierVersionSetAsideLeavesTheThemesFolder(_ coloursChangeFirst: Bool) throws {
            defer { finish() }
            home.write("{}", to: ".config/zed/settings.json")
            #expect(run(["zed"]) == [])
            home.write("by hand", to: ".config/zed/themes/kalon.json.before-kalon")
            if coloursChangeFirst { #expect(run(["zed"]) == [] && names(in: ".config/zed/themes") == ["kalon.json"]) }
            #expect(run([]) == [] && home.text(".config/zed/themes/kalon.json") == "by hand" && names(in: ".config/zed/themes") == ["kalon.json"])
        }
        /// A link is set aside as it is, also one that leads nowhere from Kalon's folder.
        @Test func aLinkSetAsideComesBackAsALink() throws {
            defer { finish() }
            home.write("{}", to: ".config/zed/settings.json")
            home.write("mine", to: ".config/zed/mine.json")
            let themes = home.folder.appendingPathComponent(".config/zed/themes")
            try FileManager.default.createDirectory(at: themes, withIntermediateDirectories: true)
            let link = themes.appendingPathComponent("kalon.json").path
            try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "../mine.json")
            #expect(run(["zed"]) == [] && run(["zed"]) == [] && home.text(".config/zed/mine.json") == "mine")
            #expect(names(in: ".config/zed/themes") == ["kalon.json"] && (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) == nil)
            #expect(run([]) == [] && (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) == "../mine.json")
        }
        @Test func eachVaultGetsItsOwnThemeBack() throws {
            defer { finish() }
            func vaults(_ names: [String]) {
                let list = names.map { "\"\($0)\":{\"path\":\"\(home.folder.path)/\($0)\"}" }.joined(separator: ",")
                home.write("{\"vaults\":{\(list)}}", to: "Library/Application Support/obsidian/obsidian.json")
                for name in names where home.text(name + "/.obsidian/appearance.json") == nil {
                    home.write("{\"cssTheme\":\"of \(name)\"}", to: name + "/.obsidian/appearance.json")
                }
            }
            vaults(["b", "c"])
            #expect(run(["obsidian"]) == [])
            vaults(["a", "b", "c"])
            #expect(run(["obsidian"]) == [] && run([]) == [])
            #expect(["a", "b", "c"].map { home.text($0 + "/.obsidian/appearance.json")?.filter { $0 != " " } } == ["a", "b", "c"].map { "{\"cssTheme\":\"of\($0)\"}" })
        }
        /// Moving one app leaves the other chosen ones on.
        @Test func oneAppMovingSwitchesNoOtherOff() throws {
            defer { finish() }
            oldZed(ours)
            home.write("theme = old\n", to: ".config/ghostty/config")
            #expect(run(["ghostty"]) == [])
            var told: [String] = []
            #expect(
                run(["ghostty", "zed"]) {
                    told.append($0.id)
                    return true
                } == [])
            #expect(home.text(".config/ghostty/config") == "theme = light:Kalon Light,dark:Kalon Dark\n" && told == ["zed"])
        }
        /// Only the theme file Kalon wrote goes. Whatever else lies in the old folder stays.
        @Test func whatElseIsInAnOldFolderStays() throws {
            defer { finish() }
            oldSpotify()
            let folder = ".config/spicetify/Themes/Wallpaper/"
            let others = ["theme.js", "assets/a.svg", "user.css"]
            for name in others { home.write("mine \(name)", to: folder + name) }
            home.write("set aside", to: folder + "color.ini.before-kalon")
            #expect(run(["spicetify"]) { _ in true } == [])
            #expect(others.map { home.text(folder + $0) } == others.map { "mine \($0)" } && home.text(folder + "color.ini") == nil)
            #expect(home.text(folder + "color.ini.before-kalon") == nil && home.text(kalon + "before-themes/" + folder + "color.ini") == "set aside")
        }
        /// A file written by hand where Kalon's stayed behind is the person's own again.
        @Test func aFileWrittenAfterSwitchingOffIsSetAside() throws {
            defer { finish() }
            home.write("{}", to: ".config/zed/settings.json")
            #expect(run(["zed"]) == [] && run([]) == [])
            home.write("by hand", to: ".config/zed/themes/kalon.json")
            #expect(run(["zed"]) == [] && run([]) == [])
            #expect(home.text(".config/zed/themes/kalon.json") == "by hand")
        }
        /// Also where the line Kalon set was changed: what a setting still names stays.
        @Test(arguments: ["theme = Kalon Dark\n", "theme = dark:Kalon Dark,light:Other\n"]) func aThemeStillNamedStaysWhenSwitchedOff(_ line: String) throws {
            defer { finish() }
            home.write("theme = old\n", to: ".config/ghostty/config")
            #expect(run(["ghostty"]) == [])
            home.write(line, to: ".config/ghostty/config")
            #expect(run([]) == [] && home.text(".config/ghostty/themes/Kalon Dark") != nil && home.text(".config/ghostty/config") == line)
        }
        /// Somebody who uses matugen themselves keeps it: without a format of before, those names were never Kalon's.
        @Test func somebodyElsesMatugenStays() throws {
            defer { finish() }
            let zed = "{\n  \"theme\": {\n    \"dark\": \"Matugen Dark\"\n  }\n}\n"
            home.write(zed, to: ".config/zed/settings.json")
            home.write("theirs", to: ".config/zed/themes/matugen.json")
            home.write("color_theme = \"matugen\"\n", to: ".config/btop/btop.conf")
            home.write("theirs", to: ".config/btop/themes/matugen.theme")
            home.write("include matugen.conf\n", to: ".config/kitty/kitty.conf")
            home.write("theirs", to: ".config/kitty/matugen.conf")
            wasOn("zed")
            #expect(run(["zed"]) == [])
            home.write(##"{"btop":{"values":[]},"kitty":{"values":[]}}"##, to: kalon + "themed-apps.json")
            #expect(run(["btop", "kitty"]) == [])
            #expect(home.text(".config/zed/settings.json") == zed && home.text(".config/zed/themes/matugen.json") == "theirs")
            #expect(home.text(".config/kitty/kitty.conf")?.contains("include matugen.conf") == true && home.text(".config/kitty/matugen.conf") == "theirs")
            #expect(home.text(".config/btop/themes/matugen.theme") == "theirs")
        }
        @Test func anotherBrokenAppStopsNoMove() throws {
            defer { finish() }
            home.write("theme = old\n", to: ".config/ghostty/config")
            oldZed(ours)
            #expect(run(["ghostty"]) == [])
            oldZed(ours)
            try FileManager.default.removeItem(at: home.folder.appendingPathComponent(".config/ghostty/config"))
            try FileManager.default.createDirectory(at: home.folder.appendingPathComponent(".config/ghostty/config"), withIntermediateDirectories: true)
            home.write(##"{"zed":{"values":[]},"ghostty":{"line":"theme = old","values":[]}}"##, to: kalon + "themed-apps.json")
            _ = run(["zed"])
            #expect(home.text(".config/zed/settings.json")?.contains("Kalon Dark") == true)
        }
        /// Stopped after the format was rewritten: the next run still knows the old files, and finishes.
        @Test func aMoveThatWasStoppedIsFinished() throws {
            defer { finish() }
            oldSpotify()
            let format = try #require(home.text("themes/spicetify/app.toml")).replacingOccurrences(of: "needs = \"~/.config/spicetify/Themes/Wallpaper\"", with: "needs = \"~/.config/spicetify\"")
                .replacingOccurrences(of: "Themes/Wallpaper", with: "Themes/Kalon")
            home.write(format, to: "themes/spicetify/app.toml")
            home.write(
                ##"{"spicetify":{"old":["~/.config/spicetify/Themes/Wallpaper/color.ini"],"names":{"Wallpaper":"Kalon"}}}"##, to: kalon + "moving-names.json")
            #expect(run(["spicetify"]) { _ in true } == [])
            #expect(home.text(".config/spicetify/Themes/Kalon/user.css") == "mine" && home.text(".config/spicetify/Themes/Wallpaper/color.ini") == nil)
            #expect(home.text(".config/spicetify/config-xpui.ini") == "current_theme          = Kalon\n" && home.text(kalon + "moving-names.json") == "{}")
        }
        @Test func oldRexThemesGoOnceRexCanBeTold() throws {
            defer { finish() }
            home.write("x", to: ".config/rex/themes/Wallpaper Light")
            home.write(
                "[rex]\nneeds = \"~/.config/rex\"\nfiles = [{ from = \"t\", to = \"~/.config/rex/themes/Wallpaper Light\" }]\nrun = 'sh apply.sh'\n",
                to: "themes/rex/app.toml")
            home.write("c", to: "themes/rex/t")
            wasOn("rex")
            #expect(run(["rex"]) { _ in false } == [] && home.text(".config/rex/themes/Wallpaper Light") != nil)
            #expect(run(["rex"]) { _ in true } == [] && home.text(".config/rex/themes/Wallpaper Light") == nil)
        }
        /// A snippet that is switched on colours whatever theme is chosen, so it stays and stays coloured.
        @Test func aSnippetStillSwitchedOnStays() throws {
            defer { finish() }
            home.write(##"{"vaults":{"a":{"path":"\##(home.folder.path)/v"}}}"##, to: "Library/Application Support/obsidian/obsidian.json")
            let chosen = "{\"cssTheme\":\"Other\",\"enabledCssSnippets\":[\n  \"matugen\"\n]}"
            home.write(chosen, to: "v/.obsidian/appearance.json")
            home.write(
                "[obsidian]\nname = \"Obsidian\"\nneeds = \"~/v/.obsidian\"\nfiles = [{ from = \"a.css\", to = \"~/v/.obsidian/snippets/matugen.css\" }]\n",
                to: "themes/obsidian/app.toml")
            home.write("a { c: {{colors.primary.default.hex}} }", to: "themes/obsidian/a.css")
            home.write("old", to: "v/.obsidian/snippets/matugen.css")
            wasOn("obsidian")
            #expect(run(["obsidian"]) == [])
            #expect(home.text("v/.obsidian/snippets/matugen.css")?.hasPrefix("a { c: #") == true && home.text("v/.obsidian/appearance.json") == chosen)
        }
        /// A first try that fails leaves the proof that the names were ours, so that the next one moves them.
        @Test func aFailedFirstTryIsFinishedByTheNext() throws {
            defer { finish() }
            let settings = "{\n  \"theme\": {\n    \"dark\": \"Noctalia Dark\"\n  }\n}\n"
            home.write(settings, to: ".config/zed/settings.json")
            home.write("{\"name\":\"Noctalia Dark\"}", to: ".config/zed/themes/kalon.json")
            wasOn("zed")
            let folder = home.folder.appendingPathComponent(".config/zed").path
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
            #expect(!run(["zed"]).isEmpty)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
            #expect(home.text(".config/zed/themes/kalon.json") == "{\"name\":\"Noctalia Dark\"}")
            #expect(run(["zed"]) == [] && home.text(".config/zed/settings.json")?.contains("\"Kalon Dark\"") == true)
        }
        @Test func aTemplateOfOnesOwnIsNotReplaced() throws {
            defer { finish() }
            home.write(##"{"vaults":{"a":{"path":"\##(home.folder.path)/v"}}}"##, to: "Library/Application Support/obsidian/obsidian.json")
            home.write("{}", to: "v/.obsidian/appearance.json")
            home.write(
                "[obsidian]\nname = \"Obsidian\"\nneeds = \"~/v/.obsidian\"\nfiles = [{ from = \"obsidian.css\", to = \"~/v/.obsidian/snippets/matugen.css\" }]\n",
                to: "themes/obsidian/app.toml")
            home.write("mine {}", to: "themes/obsidian/obsidian.css")
            #expect(run(["obsidian"]) == [])
            #expect(home.text("themes/obsidian/obsidian.css") == "mine {}")
            #expect(home.text("v/.obsidian/themes/Kalon/theme.css")?.contains("--") == true)
        }
        @Test func linesAndValuesOfOnesOwnFormatGetTheNewNames() throws {
            defer { finish() }
            home.write(
                "[zellij]\nneeds = \"~/.config/zellij\"\nfiles = [{ from = \"z\", to = \"~/.config/zellij/themes/matugen.kdl\" }]\nline = { file = \"~/.config/zellij/config.kdl\", text = 'theme \"matugen\"' }\nvalues = [{ file = \"~/.config/zellij/x.json\", key = \"theme\", value = \"matugen\" }]\n",
                to: "themes/zellij/app.toml")
            home.write("c", to: "themes/zellij/z")
            home.write("theme \"matugen\"\n", to: ".config/zellij/config.kdl")
            home.write("{\"theme\": \"matugen\"}\n", to: ".config/zellij/x.json")
            wasOn("zellij")
            #expect(run(["zellij"]) == [] && run(["zellij"]) == [])
            #expect(home.text(".config/zellij/config.kdl") == "theme \"kalon\"\n")
            #expect(home.text(".config/zellij/x.json")?.contains("\"kalon\"") == true && home.text("themes/zellij/app.toml")?.contains("matugen") == false)
        }
        @Test func aClaudeCodeFormatOfOnesOwnKeepsFollowingLightAndDark() throws {
            defer { finish() }
            home.write("{\n  \"theme\": \"custom:kalon\"\n}\n", to: ".claude/settings.json")
            home.write(
                "[claude-code]\nneeds = \"~/.claude/settings.json\"\nfiles = [{ from = \"c\", to = \"~/.claude/themes/kalon.json\" }]\n",
                to: "themes/claude-code/app.toml")
            home.write("c", to: "themes/claude-code/c")
            #expect(run(["claude-code"]) == [])
            let app = try #require(AppTheme.all(home.folder, shipped: store).first { $0.id == "claude-code" })
            #expect(app.run == "sh claude-code-apply.sh" && home.text("themes/claude-code/claude-code-apply.sh") != nil)
        }
        @Test func openCodesOwnChoiceIsMovedToo() throws {
            defer { finish() }
            home.write(
                "[opencode]\nneeds = \"~/.config/opencode\"\nfiles = [{ from = \"o\", to = \"~/.config/opencode/themes/matugen.json\" }]\n",
                to: "themes/opencode/app.toml")
            home.write("o", to: "themes/opencode/o")
            home.write("old", to: ".config/opencode/themes/matugen.json")
            home.write("{\"theme\":\"matugen\"}", to: ".local/state/opencode/kv.json")
            wasOn("opencode")
            #expect(run(["opencode"]) == [] && home.text(".local/state/opencode/kv.json") == "{\"theme\":\"kalon\"}")
        }
        /// Where the theme file is the setting itself, switching off takes away what Kalon alone made.
        @Test func switchingOffRemovesAFileThatIsTheSetting() throws {
            defer { finish() }
            home.write("x", to: ".config/theke/config.toml")
            home.write("[yazi]\nneeds = \"~/.config/yazi\"\nfiles = [{ from = \"y\", to = \"~/.config/yazi/theme.toml\" }]\n", to: "themes/yazi/app.toml")
            home.write("c = 1\n", to: "themes/yazi/y")
            home.write("x", to: ".config/yazi/yazi.toml")
            #expect(run(["theke", "yazi"]) == [] && run([]) == [])
            #expect(home.text(".config/theke/colors.toml") == nil && home.text(".config/yazi/theme.toml") == nil)
        }
        /// The job is ended after a minute, and the programs it starts are what takes long. The disk as it is while
        /// each of them runs is what a run cut off there leaves behind.
        @Test func aRunCutOffAtAnyAppIsFinishedByTheNext() throws {
            defer { finish() }
            let files = FileManager.default
            let start = home.folder.appendingPathComponent("start")
            HomeFolder.path = start.path
            func write(_ text: String, _ path: String) { home.write(text, to: "start/" + path) }
            func format(_ id: String, _ needs: String, _ to: String) {
                write("[\(id)]\nneeds = \"\(needs)\"\nfiles = [{ from = \"t\", to = \"\(to)\" }]\nrun = 'sh apply.sh'\n", "themes/\(id)/app.toml")
                write("c = 1\n", "themes/\(id)/t")
            }
            format("rex", "~/.config/rex", "~/.config/rex/themes/Wallpaper Dark")
            format("spicetify", "~/.config/spicetify/Themes/Wallpaper", "~/.config/spicetify/Themes/Wallpaper/color.ini")
            write("old rex", ".config/rex/themes/Wallpaper Dark")
            write("old", ".config/spicetify/Themes/Wallpaper/color.ini")
            write("mine", ".config/spicetify/Themes/Wallpaper/user.css")
            write("current_theme          = Wallpaper\n", ".config/spicetify/config-xpui.ini")
            write("{\n  \"theme\": {\n    \"dark\": \"Noctalia Dark\"\n  }\n}\n", ".config/zed/settings.json")
            write("{\"name\":\"Noctalia Dark\"}", ".config/zed/themes/kalon.json")
            write("theme = kalon\n", ".config/ghostty/config")
            write("g", ".config/ghostty/themes/kalon")
            write(#"{"ghostty":{"values":[]},"rex":{"values":[]},"spicetify":{"values":[]},"zed":{"values":[]}}"#, kalon + "themed-apps.json")
            let chosen = ["ghostty", "rex", "spicetify", "zed"]
            func go(_ at: URL, _ tell: @escaping (AppTheme) -> Bool) -> [String] {
                HomeFolder.path = at.path
                return AppThemes.run(chosen, own: at, shipped: store, template: template, tell: tell)
            }
            /// Every file but Kalon's own notes.
            func disk(_ at: URL) -> [String: String] {
                let all = (files.enumerator(atPath: at.path)?.allObjects as? [String] ?? []).filter { !$0.hasPrefix("Library") }
                return Dictionary(uniqueKeysWithValues: all.compactMap { path in (try? String(contentsOf: at.appendingPathComponent(path), encoding: .utf8)).map { (path, $0) } })
            }
            var cuts: [(id: String, at: URL)] = []
            #expect(
                go(start) { app in
                    let at = home.folder.appendingPathComponent("cut-\(cuts.count)")
                    try? files.copyItem(at: start, to: at)
                    cuts.append((app.id, at))
                    return true
                } == [])
            let whole = disk(start)
            #expect(Set(cuts.map(\.id)) == Set(chosen))
            for cut in cuts {
                #expect(go(cut.at) { _ in true } == [], "cut at \(cut.id)")
                #expect(disk(cut.at) == whole, "cut at \(cut.id)")
            }
        }
        @Test func onlyWholeNamesAreRenamed() {
            defer { finish() }
            #expect(Renaming.rename("custom:kalon-dark custom:kalon.", ["custom:kalon": "x"]) == "custom:kalon-dark x.")
        }
        /// A template only gives colours: no letters, sizes, spaces, corners or hidden parts.
        @Test func templatesOnlyColour() throws {
            defer { finish() }
            let shape = try Regex(#"(?i)\b(font|radius|padding|margin|spacing|opacity|bold|italic|underline|modifiers|display|visibility|height|width)\b"#)
            // Noctalia's Helix and WezTerm templates also set bold and italic. They came so and are left so.
            for name in try FileManager.default.contentsOfDirectory(atPath: store.path) {
                guard !["apps.toml", "helix.toml", "wezterm.toml"].contains(name), !name.hasSuffix(".sh"), !name.hasSuffix(".txt") else { continue }
                let text = try String(contentsOf: store.appendingPathComponent(name), encoding: .utf8)
                for line in text.components(separatedBy: "\n") {
                    // A colour's own name may say such a word: "--bold-color" is the colour of bold words.
                    let plain = line.replacing(#/[A-Za-z]*[-_.][-_.A-Za-z]*/#, with: "")
                    #expect(!plain.contains(shape), "\(name): \(line)")
                }
            }
        }
        /// Red stays red in a terminal, and so on: only its shade follows the palette.
        @Test func terminalsKeepTheirColoursByName() throws {
            defer { finish() }
            var side = ["primary": "#777777", "surface": "#101010", "on_surface": "#eeeeee"]
            side = Palette.complete(side, dark: true)
            let names = ["red", "green", "yellow", "blue", "magenta", "cyan"]
            for (i, name) in names.enumerated() {
                for kind in ["terminal_normal_", "terminal_bright_", ""] { side[kind + name] = "#0000\(i + 1)\(i + 1)" }
            }
            let template = Template(dark: side, light: side, isDark: true)
            let places: [(String, (Int, String) -> String)] = [
                ("ghostty", { i, _ in "(?m)^palette = \(i + 1)=#0000(\\d\\d)" }),
                ("kitty.conf", { i, _ in "(?m)^color\(i + 1)\\s+#0000(\\d\\d)" }),
                ("zed.json", { _, n in "\"terminal\\.ansi\\.\(n)\": \"#0000(\\d\\d)\"" }),
                ("vscode.json", { _, n in "\"terminal\\.ansi\(n.capitalized)\": \"#0000(\\d\\d)\"" }),
                ("nvim.lua", { i, _ in "terminal_color_\(i + 1) = \"#0000(\\d\\d)\"" }),
                ("zellij.kdl", { _, n in "(?m)^\\s*\(n) \"#0000(\\d\\d)\"" }),
            ]
            for (file, pattern) in places {
                let filled = try template.fill(String(contentsOf: store.appendingPathComponent(file), encoding: .utf8))
                for (i, name) in names.enumerated() {
                    let match = try Regex(pattern(i, name)).firstMatch(in: filled)
                    #expect(match.map { String($0.output[1].substring!) } == "\(i + 1)\(i + 1)", "\(file) \(name)")
                }
            }
        }
        @Test func aThemeChosenByThePersonStays() throws {
            defer { finish() }
            let own = "{\n  \"theme\": {\n    \"light\": \"One Light\",\n    \"dark\": \"One Dark\"\n  }\n}\n"
            oldZed(own)
            #expect(run(["zed"]) == [] && home.text(".config/zed/settings.json") == own)
        }
        @Test func anAppThatIsOffIsNotTouched() throws {
            defer { finish() }
            oldZed(ours)
            try FileManager.default.removeItem(at: home.folder.appendingPathComponent("Library/Application Support/Kalon/themed-apps.json"))
            #expect(run([]) == [] && home.text(".config/zed/settings.json") == ours && home.text("themes/zed/app.toml")?.contains("matugen") == true)
        }
        /// Obsidian keeps a list of its vaults, and each gets the theme.
        @Test func obsidianGetsAThemeInEveryVault() throws {
            defer { finish() }
            let vault = home.folder.appendingPathComponent("somewhere/v")
            home.write(##"{"vaults":{"a":{"path":"\##(vault.path)"}}}"##, to: "Library/Application Support/obsidian/obsidian.json")
            home.write("{\n  \"cssTheme\": \"Other\",\n  \"x\": 1\n}", to: "somewhere/v/.obsidian/appearance.json")
            #expect(try shipped("obsidian").present)
            #expect(run(["obsidian"]) == [])
            #expect(home.text("somewhere/v/.obsidian/themes/Kalon/manifest.json")?.contains("\"name\": \"Kalon\"") == true)
            #expect(home.text("somewhere/v/.obsidian/themes/Kalon/theme.css")?.contains(".theme-light") == true)
            #expect(home.text("somewhere/v/.obsidian/appearance.json") == "{\n  \"cssTheme\": \"Kalon\",\n  \"x\": 1\n}")
            #expect(run([]) == [] && home.text("somewhere/v/.obsidian/appearance.json")?.contains("\"Other\"") == true)
        }
        /// Already on through the old snippets: the theme comes, the chosen theme and the snippet list stay.
        @Test func obsidianSnippetsOfBeforeMakeRoomForTheTheme() throws {
            defer { finish() }
            home.write(##"{"vaults":{"a":{"path":"\##(home.folder.path)/v"}}}"##, to: "Library/Application Support/obsidian/obsidian.json")
            let chosen = "{\"cssTheme\":\"Other\",\"enabledCssSnippets\":[\"paper\"]}"
            home.write(chosen, to: "v/.obsidian/appearance.json")
            home.write(
                "[obsidian]\nname = \"Obsidian\"\nneeds = \"~/v/.obsidian\"\nfiles = [{ from = \"a.css\", to = \"~/v/.obsidian/snippets/matugen.css\" }, { from = \"a.css\", to = \"~/v/.obsidian/snippets/paper.css\" }]\n",
                to: "themes/obsidian/app.toml")
            home.write("a {}", to: "themes/obsidian/a.css")
            home.write("old", to: "v/.obsidian/snippets/matugen.css")
            home.write(##"{"obsidian":{"values":[]}}"##, to: "Library/Application Support/Kalon/themed-apps.json")
            #expect(run(["obsidian"]) == [])
            #expect(home.text("v/.obsidian/themes/Kalon/theme.css") != nil && home.text("v/.obsidian/snippets/paper.css") == "a {}")
            #expect(home.text("v/.obsidian/snippets/matugen.css") == nil && home.text("v/.obsidian/appearance.json") == chosen)
        }
        /// Spicetify puts a theme's theme.js into Spotify. This one wears new colours while Spotify runs.
        @Test func spotifyGetsTheScriptThatLooksForNewColours() throws {
            defer { finish() }
            home.write("", to: ".config/spicetify/config-xpui.ini")
            #expect(run(["spicetify"]) { _ in true } == [])
            let script = try #require(home.text(".config/spicetify/Themes/Kalon/theme.js"))
            #expect(script == (try String(contentsOf: store.appendingPathComponent("spicetify-theme.js"), encoding: .utf8)) && script.contains("/colors.css"))
            #expect(home.text(".config/spicetify/Themes/Kalon/color.ini") != nil)
        }
        @Test func firefoxFindsItsProfile() throws {
            defer { finish() }
            home.write(
                "[Profile1]\nPath=Profiles/other\nDefault=1\n[InstallX]\nDefault=Profiles/used one\n",
                to: "Library/Application Support/Firefox/profiles.ini")
            home.write("#x {}\n", to: "Library/Application Support/Firefox/Profiles/used one/chrome/userChrome.css")
            #expect(run(["firefox"]) == [])
            let chrome = "Library/Application Support/Firefox/Profiles/used one/chrome/"
            #expect(home.text(chrome + "userChrome.css") == "@import \"kalon.css\";\n#x {}\n" && home.text(chrome + "kalon.css") != nil)
            #expect(run([]) == [] && home.text(chrome + "userChrome.css") == "#x {}\n")
        }
        @Test func aProgramAloneIsEnoughToBeListed() throws {
            defer { finish() }
            #expect(try !shipped("fzf").present)
            home.write("", to: ".local/bin/fzf")
            #expect(try shipped("fzf").present)
        }
        /// Claude Code's program changes its setting only from a theme of ours.
        @Test(arguments: [("custom:kalon-light", "custom:kalon-dark"), ("custom:kalon", "custom:kalon-dark"), ("custom:wallpaper-light", "custom:kalon-dark"), ("light-daltonized", "light-daltonized"), ("custom:kalon-mine", "custom:kalon-mine"), ("custom:wallpaper-x", "custom:wallpaper-x")])
        func claudeCodeFollowsOnlyFromOurs(_ before: String, _ after: String) throws {
            defer { finish() }
            home.write("{\n  \"theme\": \"\(before)\"\n}\n", to: ".claude/settings.json")
            try runScript("claude-code-apply.sh")
            #expect(home.text(".claude/settings.json")?.contains("\"\(after)\"") == true)
        }
        private func runScript(_ name: String) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [store.appendingPathComponent(name).path]
            process.environment = ["HOME": home.folder.path, "KALON_MODE": "dark", "KALON_NAME": ThemeName.title, "KALON_FILE": ThemeName.file]
            process.currentDirectoryURL = home.folder
            try process.run()
            process.waitUntilExit()
        }
        /// Every shipped template, filled from every palette and from pale and strong pictures, on both sides.
        @Test func textCanBeReadEverywhere() throws {
            defer { finish() }
            var palettes: [(String, [String: String], [String: String])] = []
            for url in try FileManager.default.contentsOfDirectory(at: Project.store.appendingPathComponent("palettes"), includingPropertiesForKeys: nil)
            where url.pathExtension == "json" {
                let sides = try #require(Palette.read(Data(contentsOf: url)))
                palettes.append((url.lastPathComponent, sides["dark"] as! [String: String], sides["light"] as! [String: String]))
            }
            for hue in stride(from: 0.0, to: 360, by: 60) {
                for (chroma, style) in [(0.02, WallpaperColors.Style.soft), (0.3, .vivid)] {
                    let source = PictureColors(hue: hue, chroma: chroma, second: nil)
                    palettes.append(("\(hue) \(style)", WallpaperColors.side(source, style, dark: true), WallpaperColors.side(source, style, dark: false)))
                }
            }
            // For each template: which text stands on which ground.
            let pairs: [(String, String, String)] = [
                ("ghostty", #"(?m)^foreground = (#\w{6})"#, #"(?m)^background = (#\w{6})"#),
                ("zed.json", #""editor\.foreground": "(#\w{6})"#, #""editor\.background": "(#\w{6})"#),
                ("obsidian.css", #"--text-normal: (#\w{6})"#, #"--background-primary: (#\w{6})"#),
                ("nvim.lua", ##"Normal = \{ fg = "(#\w{6})"##, ##"Normal = \{ fg = "#\w{6}", bg = "(#\w{6})"##),
                ("vscode.json", #""editor\.foreground": "(#\w{6})"#, #""editor\.background": "(#\w{6})"#),
                ("obs-dark.ovt", #"--text: (#\w{6})"#, #"--bg_base: (#\w{6})"#),
                ("obs-light.ovt", #"--text: (#\w{6})"#, #"--bg_base: (#\w{6})"#),
                ("pi.json", #""text": "(#\w{6})"#, #""userMessageBg": "(#\w{6})"#),
                ("delta.gitconfig", #"plus-style = syntax "(#\w{6})""#, #"plus-style = syntax "(#\w{6})""#),
                ("fzf.sh", #"fg:(#\w{6})"#, #"bg:(#\w{6})"#),
                ("theke.toml", #"(?m)^text = "(#\w{6})"#, #"(?m)^panel = "(#\w{6})"#),
                ("herdr.json", #""foreground": "(#\w{6})"#, #""background": "(#\w{6})"#),
                ("firefox.css", #"--toolbar-text-color: (#\w{6})"#, #"--toolbar-background-color: (#\w{6})"#),
                ("cmdr.css", #"--color-text-primary: (#\w{6})"#, #"--color-bg-primary: (#\w{6})"#),
                ("zellij.kdl", ##"fg "(#\w{6})"##, ##"bg "(#\w{6})"##),
                ("spicetify.ini", #"(?m)^text\s*= (\w{6})"#, #"(?m)^main\s*= (\w{6})"#),
            ]
            for (file, ink, ground) in pairs {
                let text = try String(contentsOf: store.appendingPathComponent(file), encoding: .utf8)
                for (name, dark, light) in palettes {
                    for side in ["dark", "light"] {
                        let filled = try Template(dark: dark, light: light, isDark: true).side(side).fill(text)
                        func color(_ pattern: String) throws -> String {
                            let match = try #require(try Regex(pattern).firstMatch(in: filled), "\(file): \(pattern)")
                            let hex = String(match.output[1].substring!)
                            return hex.hasPrefix("#") ? hex : "#" + hex
                        }
                        if file == "delta.gitconfig" {
                            #expect(Palette.contrast(try color(ink), (side == "dark" ? dark : light)["on_surface"]!) >= 4.5, "\(file) \(name) \(side)")
                        } else {
                            #expect(Palette.contrast(try color(ink), try color(ground)) >= 4.5, "\(file) \(name) \(side)")
                        }
                    }
                }
            }
        }
    }
}
