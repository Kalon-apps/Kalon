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
            #expect(home.text(".config/zed/themes/matugen.json") == nil)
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
        @Test(arguments: [("custom:wallpaper-light", "custom:kalon-dark"), ("custom:kalon", "custom:kalon-dark"), ("light-daltonized", "light-daltonized")])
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
