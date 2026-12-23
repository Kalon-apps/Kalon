import AppKit
import Testing

@testable import dbar

/// What the bar can do, as commands for the launcher. Nothing here is carried out: these tests only read the commands.
@MainActor @Suite struct ActionsInTheLauncher {
    private let home = Home("[bar]\nleft = [\"clock\"]\ncenter = []\nright = [\"hello\"]\n"), all: [String: String]
    init() {
        #expect(Project.ready)
        home.write("name = \"Hello\"\nicon = \"hand.wave\"\ndescription = \"Says hello.\"\n", to: "extensions/hello/extension.toml")
        home.write("name = \"Away\"\n", to: "extensions/away/extension.toml")
        all = SettingsModel(file: home.file).actionCommands(program: "/a \"b\"/dbar", beside: Project.store)
    }
    private func head(_ text: String) throws -> Table {
        try Toml.parse(text.components(separatedBy: "]]")[0].replacingOccurrences(of: "--[[raymarch\n", with: ""))
    }
    private func runs(_ action: String) -> Bool { all.values.contains { $0.contains("\"do\", \"\(action)\"})") } }
    /// The commands that came with dbar before, a file each.
    private var fixed: String {
        let folder = Project.store.appendingPathComponent("raymarch")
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
        for action in Actions.typed { #expect(all.values.contains { $0.contains("\"do\", \"\(action.name).\" .. raymarch.query})") }, "\(action.name)") }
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
                file.hasPrefix("dbar-do-") && file.count < 200 && file.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }, "\(file)"
            )
            let said = try head(text)
            let name = try #require(said["name"] as? String)
            #expect(names.insert(name).inserted, "two are called \(name)")
            #expect((said["description"] as? String)?.isEmpty == false && ["silent"].contains(said["output"] as? String), "\(name)")
            let symbol = try #require(said["symbol"] as? String)
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(name): there is no picture \(symbol)")
            #expect(text.contains("raymarch.exec({\"/a \\\"b\\\"/dbar\", \"do\", "))
            #expect((said["argument"] != nil) == text.contains("raymarch.query"), "\(name)")
        }
    }

    /// A command runs without the sandbox an extension lives in, so nothing an extension says about itself may become part of what it runs.
    @Test func wordsOfAnExtensionStayWords() throws {
        home.write("name = \"]]]os.execute('evil')--\"\ndescription = \"]]\\nos.execute('evil')\"\nicon = \"a]]b\"\n", to: "extensions/hello/extension.toml")
        let text = try #require(
            SettingsModel(file: home.file).actionCommands(program: "/dbar", beside: Project.store).values.first { $0.contains("panel.hello") })
        let parts = text.components(separatedBy: "]]")
        #expect(parts.count == 2 && parts[1] == "\nraymarch.exec({\"/dbar\", \"do\", \"panel.hello\"})\n", "\(text)")
        #expect((try head(text)["description"] as? String)?.contains("evil") == true)
    }

    /// The launcher looks in the name and in the file's name, and takes "-", "_" and "." for a space.
    /// It accepts more than this, such as letters with gaps between them, but then other things come first.
    private func finds(_ words: String) -> [String] {
        func plain(_ text: String) -> String { " " + text.lowercased().map { "-_.:/".contains($0) ? " " : String($0) }.joined() }
        return all.filter { file, text in
            let place = plain((((try? head(text))?["name"] as? String) ?? "") + " " + file)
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
        ("bar settings colours", "settings.colors"), ("bar settings colors", "settings.colors"), ("open hello", "panel.hello"),
    ])
    func everydayWordsFindIt(_ words: String, _ action: String) { #expect(finds(words).contains(action), "“\(words)” finds \(finds(words))") }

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
        init() { Raymarch.home = home.folder.appendingPathComponent("raymarch") }
        private var files: Set<String> {
            Set((try? FileManager.default.contentsOfDirectory(atPath: Raymarch.home.appendingPathComponent("commands").path)) ?? [])
        }
        private func connect(_ more: [String: String]) throws {
            try Raymarch.connect(store: Project.store, bar: "/dbar", settings: "/settings", looks: [], palettes: [], more: more)
        }
        @Test func comeAndGoWithoutTouchingYours() throws {
            home.write("return 1\n", to: "raymarch/commands/mine.lua")
            home.write("return 2\n", to: "raymarch/commands/dbar-mine.lua")
            home.write("return 3\n", to: "raymarch/commands/dbar-do-notes.txt")
            let yours: Set = ["mine.lua", "dbar-mine.lua", "dbar-do-notes.txt"]
            try connect(["dbar-do-old": "return 1", "dbar-set-gap": "return 1"])
            #expect(files.isSuperset(of: yours.union(["dbar-do-old.lua", "dbar-set-gap.lua", "dbar-toggle.lua"])))
            try connect(["dbar-do-new": "return 1", "dbar-set-gap": "return 1"])
            #expect(files.contains("dbar-do-new.lua") && files.contains("dbar-set-gap.lua") && !files.contains("dbar-do-old.lua"))
            Raymarch.disconnect(store: Project.store)
            #expect(files == yours)
        }
        /// One line for each would bury the person's own commands in the Settings app.
        @Test func doNotFillTheListsOfTheSettingsApp() throws {
            home.write("return 1\n", to: "raymarch/commands/mine.lua")
            try connect(["dbar-do-old": "return 1", "dbar-set-gap": "return 1"])
            #expect(Launcher.files.map(\.id).contains("mine") && !Launcher.files.contains { $0.id.hasPrefix("dbar-do-") || $0.id.hasPrefix("dbar-set-") })
        }
    }
}
