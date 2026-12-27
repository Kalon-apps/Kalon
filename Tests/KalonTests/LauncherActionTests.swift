import AppKit
import Testing

@testable import Kalon

/// What the bar can do, as commands for the launcher. Nothing here is carried out: these tests only read the commands.
@MainActor @Suite struct ActionsInTheLauncher {
    private let home = Home("[bar]\nleft = [\"clock\"]\ncenter = []\nright = [\"hello\"]\n"), all: [String: String]
    init() {
        #expect(Project.ready)
        home.write("name = \"Hello\"\nicon = \"hand.wave\"\ndescription = \"Says hello.\"\n", to: "extensions/hello/extension.toml")
        home.write("name = \"Away\"\n", to: "extensions/away/extension.toml")
        all = SettingsModel(file: home.file).actionCommands(program: "/a \"b\"/kalon", icon: Self.icon, beside: Project.store, lists: false)
    }
    private static let icon = "/a \"b\"/Kalon Settings.app"
    private func head(_ text: String) throws -> Table {
        try Toml.parse(text.components(separatedBy: "]]")[0].replacingOccurrences(of: "--[[thyra\n", with: ""))
    }
    private func runs(_ action: String) -> Bool { all.values.contains { $0.contains("\"do\", \"\(action)\"})") } }
    /// The commands that came with Kalon before, a file each.
    private var fixed: String {
        let folder = Project.store.appendingPathComponent("launcher")
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).compactMap {
            try? String(contentsOf: $0, encoding: .utf8)
        }.joined()
    }

    /// An action somebody adds later is a command by itself, or says that the launcher has no use for it.
    @Test func everyActionIsThere() {
        for action in Actions.panels + Actions.all {
            let wanted = !action.personal && action.launcher && !fixed.contains("\"do\", \"\(action.name)\"")
            #expect(runs(action.name) == wanted, "\(action.name)")
        }
        for action in Actions.typed { #expect(all.values.contains { $0.contains("\"do\", \"\(action.name).\" .. thyra.query})") }, "\(action.name)") }
        for page in Page.all { #expect(runs("settings." + page.id), "\(page.id)") }
        #expect(runs("panel.hello") && !runs("panel.away"))  // what is in the bar
        #expect(runs("night_light.toggle") && runs("bar.reload") && runs("panel.session"))
    }
    /// The running bar refuses these to every other program, so a command for one would do nothing.
    @Test func whatOnlyThePersonMayDoIsNotOffered() {
        for action in Actions.all.filter(\.personal) { #expect(!runs(action.name), "\(action.name)") }
    }
    @Test func theLauncherAcceptsEachOfThem() throws {
        #expect(all.count > 50)
        var names = Set<String>()
        for (file, text) in all {
            #expect(
                file.hasPrefix("kalon-do-") && file.count < 200 && file.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) },
                "\(file)"
            )
            let said = try head(text)
            let name = try #require(said["name"] as? String)
            #expect(names.insert(name).inserted, "two are called \(name)")
            #expect((said["description"] as? String)?.isEmpty == false && ["silent"].contains(said["output"] as? String), "\(name)")
            let symbol = try #require(said["symbol"] as? String)
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(name): there is no picture \(symbol)")
            #expect(text.contains("thyra.exec({\"/a \\\"b\\\"/kalon\", \"do\", "))
            #expect((said["argument"] != nil) == text.contains("thyra.query"), "\(name)")
        }
    }

    /// All the names are there to choose from by typing a few letters. The launcher finds a saved desktop without opening the command first.
    @Test func namesAreThereToChooseFrom() throws {
        let odd = "Night ]] \"two\" 東京"
        for name in ["Old Gruvboxy", odd] { home.write("", to: "desktops/\(name)/desktop.toml") }
        home.write("[bar]\n", to: "bars/Thin.toml")
        func made(_ action: String) throws -> String {
            let all = SettingsModel(file: home.file).actionCommands(program: "/k", icon: "", beside: Project.store, lists: true)
            return try #require(all.first { $0.key.hasPrefix("kalon-do-" + action.replacingOccurrences(of: ".", with: "-")) }?.value)
        }
        let desktops = try made("desktop.use")
        #expect(try Set(head(desktops)["choices"] as? [String] ?? []) == ["Old Gruvboxy", odd] && head(desktops)["search_choices"] as? Bool == true)
        #expect(desktops.components(separatedBy: "]]").count == 2)
        let bars = try head(made("bar.use"))
        #expect(bars["choices"] as? [String] == ["Thin"] && bars["search_choices"] == nil)
        for (action, side) in [("sound.output", "output"), ("sound.input", "input")] {
            let text = try made(action)
            #expect(try head(text)["output"] as? String == "items" && text.contains("thyra.exec({\"/k\", \"sounds\", \"\(side)\"})"))
            #expect(text.contains("run = {\"/k\", \"do\", \"\(action).\" .. name}"))
        }
    }
    /// A few letters are enough where no list is shown, such as in the terminal.
    @Test func aFewLettersFindTheDesktop() {
        let names = ["MInimal monochrome", "Old Gruvboxy"]
        for typed in ["gruv", "GRUV", "old", "Old Gruvboxy"] { #expect(Actions.near(typed, in: names) == "Old Gruvboxy", "\(typed)") }
    }

    /// A command runs without the sandbox an extension lives in, so nothing an extension says about itself may become part of what it runs.
    @Test func wordsOfAnExtensionStayWords() throws {
        home.write("name = \"]]]os.execute('evil')--\"\ndescription = \"]]\\nos.execute('evil')\"\nicon = \"a]]b\"\n", to: "extensions/hello/extension.toml")
        let text = try #require(
            SettingsModel(file: home.file).actionCommands(program: "/kalon", icon: "", beside: Project.store).values.first { $0.contains("panel.hello") })
        let parts = text.components(separatedBy: "]]")
        #expect(parts.count == 2 && parts[1] == "\nthyra.exec({\"/kalon\", \"do\", \"panel.hello\"})\n", "\(text)")
        #expect((try head(text)["description"] as? String)?.contains("evil") == true)
    }

    /// The launcher looks in the name and in the file's name, and takes "-", "_" and "." for a space.
    /// It accepts more than this, such as letters with gaps between them, but then other things come first.
    private func finds(_ words: String) -> [String] {
        func plain(_ text: String) -> String { " " + text.lowercased().map { "-_.:/".contains($0) ? " " : String($0) }.joined() }
        return all.filter { file, text in
            let said = try? head(text)
            let place = plain([said?["name"] as? String ?? "", file, said?["words"] as? String ?? ""].joined(separator: " "))
            return place.contains(plain(words)) || words.split(separator: " ").allSatisfy { place.contains(" " + $0.lowercased()) }
        }.compactMap { $0.value.components(separatedBy: "\"do\", \"").last?.components(separatedBy: "\"")[0] }
    }
    @Test(arguments: [
        ("night light", "night_light.toggle"), ("night shift", "night_light.toggle"), ("blue light filter", "night_light.toggle"),
        ("warmth", "night_light.warmth."), ("night light warmth", "night_light.warmth."), ("dark mode", "dark_mode.toggle"), ("light mode", "dark_mode.toggle"),
        ("true tone", "true_tone.toggle"), ("turn on night light", "night_light.toggle"), ("turn off bluetooth", "bluetooth.toggle"),
        ("focus mode", "notifications.quiet"), ("turn up volume", "volume.up"), ("wifi", "wifi.toggle"), ("wi-fi", "wifi.toggle"), ("wireless", "wifi.toggle"),
        ("bluetooth", "bluetooth.toggle"),
        ("do not disturb", "notifications.quiet"), ("dnd", "notifications.quiet"), ("focus", "notifications.quiet"), ("silence", "notifications.quiet"),
        ("caffeine", "awake.toggle"), ("coffee", "awake.toggle"), ("keep awake", "awake.toggle"), ("stay awake", "awake.toggle"), ("no sleep", "awake.toggle"),
        ("lid", "lid.toggle"), ("clamshell", "lid.toggle"), ("mute", "volume.mute"), ("unmute", "volume.mute"), ("mute speaker", "volume.mute"),
        ("mic", "microphone.mute"), ("mute mic", "microphone.mute"), ("unmute microphone", "microphone.mute"), ("mic level", "microphone.set."),
        ("volume", "volume.set."), ("set volume", "volume.set."), ("speakers", "sound.output."), ("louder", "volume.up"), ("quieter", "volume.down"),
        ("brightness", "brightness.set."), ("dim", "brightness.down"), ("brighter", "brightness.up"),
        ("speaker", "sound.output."), ("headphones", "sound.output."), ("airpods", "sound.output."), ("audio output", "sound.output."),
        ("choose microphone", "sound.input."), ("audio input", "sound.input."), ("wallpaper", "wallpaper.next"), ("change background", "wallpaper.next"),
        ("wallpaper", "wallpaper.pick"), ("wallpaper picker", "wallpaper.pick"), ("choose background", "wallpaper.pick"),
        ("lock", "session.lock"), ("lock screen", "session.lock"), ("log out", "panel.session"), ("logout", "panel.session"),
        ("screen recording", "screenshot.open"), ("record screen", "screenshot.open"), ("play", "music.toggle"), ("pause", "music.toggle"),
        ("next song", "music.next"), ("skip song", "music.next"), ("next track", "music.next"), ("previous track", "music.previous"),
        ("calendar", "panel.calendar"),
        ("battery", "panel.battery"), ("cpu", "panel.control.system"), ("memory", "panel.control.system"), ("forecast", "panel.control.weather"),
        ("notification center", "panel.control.notifications"), ("notification centre", "panel.control.notifications"),
        ("clear notifications", "notifications.clear"), ("mixer", "panel.control.sound"), ("shelf", "panel.shelf"), ("empty shelf", "shelf.clear"),
        ("saved bar", "bar.use."), ("switch bar", "bar.next"), ("save bar", "bar.save."), ("workspace", "workspace."), ("next desktop", "workspace.next"),
        ("reload bar", "bar.reload"), ("config file", "bar.config"), ("about this mac", "mac.about"), ("hide menu bar", "apple_menu.toggle"),
        ("zoom in", "zoom.in"), ("magnify", "zoom.in"), ("zoom out", "zoom.out"), ("actual size", "zoom.reset"), ("magnifier", "zoom.toggle"),
        ("bar settings colours", "settings.colors"), ("bar settings colors", "settings.colors"), ("kalon settings look", "settings.look"),
        ("bar settings look", "settings.look"), ("about kalon", "settings.about"), ("open hello", "panel.hello"),
    ])
    func everydayWordsFindIt(_ words: String, _ action: String) { #expect(finds(words).contains(action), "“\(words)” finds \(finds(words))") }

    /// What is Kalon's own shows its app. What does one clear thing shows that thing.
    @Test func kalonsOwnShowItsApp() throws {
        func app(_ action: String) throws -> String? {
            try head(#require(all.values.first { $0.contains("\"do\", \"\(action)\"") }, "\(action)"))["app"] as? String
        }
        for page in Page.all { #expect(try app("settings." + page.id) == Self.icon, "\(page.id)") }
        for own in ["bar.next", "bar.reload", "bar.config", "bar.use.", "bar.save.", "panel.bar", "wm_room.toggle", "apple_menu.toggle"] {
            #expect(try app(own) == Self.icon, "\(own)")
        }
        for other in [
            "volume.set.", "volume.up", "brightness.set.", "wifi.toggle", "music.toggle", "screenshot.open", "wallpaper.pick", "panel.calendar", "panel.hello",
            "night_light.toggle", "mac.about",
        ] {
            #expect(try app(other) == nil, "\(other)")
        }
    }
    /// The app is called Kalon Settings. The bar is only the bar: hiding it, reloading it, saving it.
    @Test func theSettingsAreCalledKalonSettings() throws {
        let names = try all.values.map { try #require(head($0)["name"] as? String) }
        #expect(names.contains("Kalon Settings: Colours") && names.contains("About Kalon") && names.contains("Reload the bar"))
        #expect(!names.contains { $0.localizedCaseInsensitiveContains("bar settings") })
        #expect(Actions.choice("settings.open")?.title == "Open Kalon Settings")
    }
    /// Thyra remembers a shortcut by the name of the file.
    @Test(arguments: [
        ("kalon-do-wallpaper-pick-picker-choose-background", "wallpaper.pick"), ("kalon-do-settings-look", "settings.look"),
        ("kalon-do-settings-colors", "settings.colors"), ("kalon-do-bar-reload-refresh-restart-bar", "bar.reload"),
    ])
    func theNamesOfTheFilesStay(_ file: String, _ action: String) { #expect(all[file]?.contains("\"\(action)\"") == true) }

    /// Of those that fit equally well, the launcher shows the one with the shortest name and words first.
    @Test(arguments: [
        ("night_light.toggle", "night_light.warmth."), ("volume.set.", "volume.up"), ("volume.set.", "volume.down"), ("brightness.set.", "brightness.up"),
        ("brightness.set.", "brightness.down"), ("wallpaper.pick", "wallpaper.next"),
    ])
    func whatIsMeantMostOftenComesFirst(_ one: String, _ other: String) throws {
        func length(_ action: String) throws -> Int {
            let one = try #require(all.first { $0.value.contains("\"do\", \"\(action)\"") })
            return try one.key.count + #require(head(one.value)["name"] as? String).count
        }
        let (first, second) = try (length(one), length(other))
        #expect(first < second)
    }
}

/// Inside the other one, because both move the launcher's folder: they take turns.
extension TheLauncherFile {
    @Suite(.serialized) @MainActor struct TheCommandsFolder {
        private let home = Home("")
        init() { LauncherApp.home = home.folder.appendingPathComponent(LauncherApp.word) }
        private func text(_ file: String) throws -> String { try String(contentsOf: LauncherCommands.folder.appendingPathComponent(file), encoding: .utf8) }
        private func head(_ file: String) throws -> Table {
            try Toml.parse(text(file).components(separatedBy: "]]")[0].replacingOccurrences(of: "--[[thyra\n", with: ""))
        }
        private var files: Set<String> {
            Set((try? FileManager.default.contentsOfDirectory(atPath: LauncherCommands.folder.path)) ?? [])
        }
        private func connect(_ more: [String: String], _ known: Set<String> = ["app", "words"]) throws {
            try LauncherCommands.connect(
                store: Project.store, bar: "/kalon", settings: "/settings", icon: "/Kalon Settings.app", looks: [], palettes: [], more: more, known: known)
        }
        /// Kalon's own commands show its app, under Kalon's name, and what they were called before still finds them.
        @Test func theyShowTheAppAndAreCalledKalon() throws {
            try connect([
                "kalon-do-one": LauncherCommands.command(name: "One", about: "", symbol: "star", app: "/A.app", words: "two", output: "silent", run: "return 1")
            ])
            for (file, name) in [
                ("kalon-change", "Kalon"), ("kalon-look", "Kalon Look"), ("kalon-colours", "Kalon Colours"), ("kalon-position", "Kalon Position"),
                ("kalon-control", "Kalon Control Center"), ("kalon-toggle", "Hide or Show Bar"),
            ] {
                let said = try head(file + ".lua")
                #expect(said["name"] as? String == name && said["app"] as? String == "/Kalon Settings.app" && said["symbol"] != nil, "\(file)")
                if name.hasPrefix("Kalon ") { #expect((said["words"] as? String)?.contains("bar") == true, "\(file)") }
            }
            for file in ["kalon-record", "kalon-shrink"] { #expect(try head(file + ".lua")["app"] == nil, "\(file)") }
            #expect(try head("kalon-do-one.lua")["app"] as? String == "/A.app" && head("kalon-do-one.lua")["words"] as? String == "two")
            #expect(try files.allSatisfy { try !text($0).contains("@") })
        }
        /// A desktop or a bar that is saved, renamed or removed is right in the launcher at once, and nothing else is written again.
        @Test func theNamesFollow() throws {
            LauncherApp.app = home.folder.appendingPathComponent("Thyra.app")
            defer { LauncherApp.app = nil }
            home.write("<plist version=\"1.0\"><dict><key>ThyraCommandKeys</key><string>app words choices search_choices</string></dict></plist>", to: "Thyra.app/Contents/Info.plist")
            home.write("[bar]\nheight = 30\n")
            let model = SettingsModel(file: home.file)
            model.store = Project.store
            model.launcherCommands(true)
            func names(_ start: String) throws -> [String]? {
                try head(#require(files.first { $0.hasPrefix(start) }))["choices"] as? [String]
            }
            #expect(try names("kalon-do-desktop-use-") == [] && names("kalon-do-bar-use-") == [])
            model.bars { try $0.save("Thin") }
            model.desktops(switching: false) { try $0.save("Old Gruvboxy", [.bar]) }
            #expect(try names("kalon-do-desktop-use-") == ["Old Gruvboxy"] && names("kalon-do-bar-use-") == ["Thin"])
            model.desktops(switching: false) { try $0.rename("Old Gruvboxy", "New") }
            #expect(try names("kalon-do-desktop-use-") == ["New"])
            #expect(try names("kalon-colours.lua")?.contains("nord") == true && names("kalon-look.lua")?.contains("flat") == true)
        }
        /// An older Thyra refuses a command that says something it does not know, so it is not told.
        @Test(arguments: [nil, "name description symbol", "name description symbol words"]) func anOlderThyraIsToldLess(_ keys: String?) throws {
            let info = keys.map { "<key>ThyraCommandKeys</key><string>\($0)</string>" } ?? ""
            home.write("<plist version=\"1.0\"><dict>\(info)</dict></plist>", to: "Thyra.app/Contents/Info.plist")
            let known = LauncherApp.commandKeys(of: home.folder.appendingPathComponent("Thyra.app"))
            #expect(known == Set((keys ?? "").split(separator: " ").map(String.init)))
            let one = LauncherCommands.command(
                name: "One", about: "a", symbol: "star", app: "/A.app", words: "two", output: "silent", run: "app = 1\nwords = 2")
            try connect(["kalon-do-one": one], known)
            for file in files {
                #expect(try head(file)["app"] == nil && head(file)["choices"] == nil, "\(file)")
                #expect(try head(file)["words"] == nil || keys?.contains("words") == true, "\(file)")
            }
            #expect(try head("kalon-look.lua")["name"] as? String == "Kalon Look" && head("kalon-look.lua")["symbol"] != nil)
            #expect(try text("kalon-do-one.lua").hasSuffix("]]\napp = 1\nwords = 2\n"))
        }
        /// “Bar Settings” only opened the app that Thyra finds by itself.
        @Test(arguments: ["Kalon", "Another"]) func theCommandThatOnlyOpenedTheSettingsGoes(_ name: String) throws {
            let old = """
                --[[thyra
                name = "Bar Settings"
                description = "Open \(name)'s settings: layout, look, widgets, colours, wallpaper and extensions of the status bar."
                symbol = "slider.horizontal.3"
                output = "silent"
                ]]
                thyra.exec({"/Applications/Kalon.app/Contents/MacOS/kalon", "do", "settings.open"})

                """
            home.write(old, to: "thyra/commands/kalon-settings.lua")
            try connect([:])
            #expect(!files.contains("kalon-settings.lua") && LauncherCommands.connected(Project.store))
            home.write(old, to: "thyra/commands/kalon-settings.lua")
            LauncherCommands.disconnect(store: Project.store)
            #expect(files.isEmpty)
            for mine in [
                old.replacingOccurrences(of: "Bar Settings", with: "My Settings"), old + "print(1)\n", old.replacingOccurrences(of: "})", with: ", \"x\"})"),
            ] {
                home.write(mine, to: "thyra/commands/kalon-settings.lua")
                try connect([:])
                LauncherCommands.disconnect(store: Project.store)
                #expect(try files == ["kalon-settings.lua"] && text("kalon-settings.lua") == mine)
            }
        }
        @Test func comeAndGoWithoutTouchingYours() throws {
            home.write("return 1\n", to: "thyra/commands/mine.lua")
            home.write("return 2\n", to: "thyra/commands/kalon-mine.lua")
            home.write("return 3\n", to: "thyra/commands/kalon-do-notes.txt")
            let yours: Set = ["mine.lua", "kalon-mine.lua", "kalon-do-notes.txt"]
            try connect(["kalon-do-old": "return 1", "kalon-set-gap": "return 1"])
            #expect(files.isSuperset(of: yours.union(["kalon-do-old.lua", "kalon-set-gap.lua", "kalon-toggle.lua"])))
            try connect(["kalon-do-new": "return 1", "kalon-set-gap": "return 1"])
            #expect(files.contains("kalon-do-new.lua") && files.contains("kalon-set-gap.lua") && !files.contains("kalon-do-old.lua"))
            LauncherCommands.disconnect(store: Project.store)
            #expect(files == yours)
        }
        /// All of them, one for every setting included, read by the launcher itself. It also has its Lua look at each, and runs none.
        @Test(.enabled(if: Project.hasLauncher)) func theLauncherReadsEachOfThem() async throws {
            home.write("[launcher]\nbar_settings = true\n")
            let model = SettingsModel(file: home.file)
            model.store = Project.store
            model.launcherCommands(true)
            #expect(files.count > 150 && files.allSatisfy { $0.hasPrefix("kalon-") })
            var said: String?
            let folder = home.folder.path
            let program = try #require(LauncherApp.program)
            run("/usr/bin/env", ["XDG_CONFIG_HOME=" + folder, "XDG_DATA_HOME=" + folder, program, "--check"]) { said = String(decoding: $0, as: UTF8.self) }
            #expect(await wait(30) { said != nil })
            let read = Set(
                (said ?? "").split(separator: "\n").filter { $0.hasPrefix(LauncherCommands.ids) }.map { String($0.dropFirst("script:lua:".count)) + ".lua" })
            #expect(read == files && said?.contains("config ok") == true, "\(files.subtracting(read).sorted().prefix(5))")
            // It takes a file with another beginning too, and then knows nothing about it. So one with a mistake in that part must be noticed.
            home.write(LauncherCommands.command(name: "Wrong", about: "", symbol: "", output: "banana", run: "return 1"), to: "thyra/commands/wrong.lua")
            var fine: Bool?
            Launcher.complaint { fine = $0 == nil }
            #expect(await wait(30) { fine != nil } && fine == false)
        }
        /// One line for each would bury the person's own commands in the Settings app.
        @Test func doNotFillTheListsOfTheSettingsApp() throws {
            home.write("return 1\n", to: "thyra/commands/mine.lua")
            try connect(["kalon-do-old": "return 1", "kalon-set-gap": "return 1"])
            #expect(Launcher.files.map(\.id).contains("mine") && !Launcher.files.contains { $0.id.hasPrefix("kalon-do-") || $0.id.hasPrefix("kalon-set-") })
        }
    }
}
