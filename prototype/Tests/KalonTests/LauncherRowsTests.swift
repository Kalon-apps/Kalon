import Foundation
import Testing

@testable import Kalon

extension TheLauncherFile {
    /// “What it shows”: one switch for each kind of row in the launcher's list.
    @Suite(.serialized, .enabled(if: Project.hasLauncher)) @MainActor struct WhatItShows {
        private let home = Home("[bar]\nleft = [\"clock\"]\n")
        init() { LauncherApp.home = home.folder.appendingPathComponent(LauncherApp.word) }

        /// The settings app with a launcher that has told what it knows.
        private func model(_ file: String = "hotkey = \"alt+d\"\n") async -> SettingsModel {
            home.write(file, to: "thyra/config.toml")
            let model = SettingsModel(file: home.file)
            model.store = Project.store
            var done = false
            model.launcher.learn { done = true }
            _ = await wait(8) { done }
            return model
        }
        private func isOn(_ model: SettingsModel, _ key: String) -> Bool? { model.own(.shows, key) as? Bool }
        /// Turns a switch and waits until the launcher has said that the file is fine. false when it did not like it.
        private func turn(_ model: SettingsModel, _ key: String, _ on: Bool) async -> Bool {
            model.set(.shows, key, on)
            return await wait(8) { isOn(model, key) == on && model.canUndo } && model.note == nil
        }
        private func value(_ model: SettingsModel, _ path: String) -> Any? {
            model.launcher.section(path.split(separator: ".").dropLast().map(String.init))[String(path.split(separator: ".").last!)]
        }

        @Test func eachKindOfRowHasASwitchInPlainWords() async {
            let launcher = await model().launcher
            let rows = launcher.rows
            #expect(rows.count == SettingsList.launcherRows.count && Set(rows.map(\.setting.key)).count == rows.count)
            for row in rows {
                #expect(!row.setting.section.isEmpty && row.setting.help.count > 10 && row.setting.type == "switch", "\(row.setting.key)")
                for path in row.on { #expect(launcher.start.get(path) is Bool, "\(path)") }
            }
            // A switch that a later launcher adds is missed here first.
            let switches = Set(rows.flatMap(\.on).map { $0.joined(separator: ".") })
            for (name, value) in launcher.section(["show"]) where value is Bool { #expect(switches.contains("show." + name), "\(name)") }
            for other in [
                "extensions.files.enabled", "extensions.calculator.enabled", "extensions.natural_calc.enabled", "extensions.system_settings.in_search",
                "extensions.spotify.enabled", "extensions.rex.in_root", "extensions.herdr.in_root", "extensions.steam.root_search", "extensions.brew.enabled",
                "extensions.semantic.enabled", "search.expanded", "appearance.footer",
            ] {
                #expect(switches.contains(other), "\(other)")
            }
        }
        /// The switches say what happens, also where the file says nothing.
        @Test func theyStartAsTheLauncherDoes() async {
            let model = await model()
            for key in ["apps", "files", "own", "mac", "launcher", "links", "sums", "web", "last", "before", "labels", "footer"] {
                #expect(isOn(model, key) == true, "\(key)")
            }
            // Half of what these need is on from the start. That does not make them show.
            for key in ["system_settings", "games", "rex", "herdr", "music", "units", "meaning"] { #expect(isOn(model, key) == false, "\(key)") }
        }
        @Test func oneThatNeedsAnotherSwitchTurnsItOnToo() async {
            let model = await model()
            #expect(await turn(model, "rex", true))
            #expect(value(model, "extensions.rex.enabled") as? Bool == true && value(model, "extensions.rex.in_root") as? Bool == true)
            model.undo()  // both at once
            #expect(await wait(8) { isOn(model, "rex") == false } && !model.canUndo)
            #expect(home.text("thyra/config.toml")?.contains(" = true") == false)
        }
        /// Off takes the rows away. The extension keeps its command.
        @Test func offLeavesTheExtensionAlone() async {
            let model = await model("[extensions.system_settings]\nenabled = true\nin_search = true\n")
            #expect(isOn(model, "system_settings") == true)
            #expect(await turn(model, "system_settings", false))
            #expect(
                value(model, "extensions.system_settings.enabled") as? Bool == true && value(model, "extensions.system_settings.in_search") as? Bool == false)
        }

        // MARK: the bar's own commands
        private let bars = "script:lua:kalon-"
        @Test func theBarsCommandsAreOneSwitch() async throws {
            let model = await model("[show]\nhide = [\"script:lua:work-\", \"spotify:\"]\n")
            model.launcherCommands(true)
            #expect(isOn(model, "bar") == true)
            #expect(await turn(model, "bar", false))
            #expect(model.launcher.list(["show", "hide"]) == ["script:lua:work-", "spotify:", bars])
            #expect(LauncherCommands.connected(Project.store))  // their keys go on working
            #expect(await turn(model, "bar", true))
            #expect(model.launcher.list(["show", "hide"]) == ["script:lua:work-", "spotify:"])
        }
        /// They are command files like the person's own, so without those the launcher shows none of them.
        @Test func theyNeedTheOwnCommands() async {
            let model = await model("[show]\nown_commands = false\nhide = [\"\(bars)\"]\n")
            model.launcherCommands(true)
            #expect(isOn(model, "bar") == false)
            #expect(await turn(model, "bar", true))
            #expect(isOn(model, "own") == true && model.launcher.list(["show", "hide"]).isEmpty)
        }
        @Test func theyAreAddedWhenTheyAreNotThereYet() async {
            let model = await model()
            #expect(isOn(model, "bar") == false && !LauncherCommands.connected(Project.store))
            model.set(.shows, "bar", true)
            #expect(isOn(model, "bar") == true && LauncherCommands.connected(Project.store))
        }

        // MARK: prefixes
        private func prefix(_ model: SettingsModel, _ key: String) -> LauncherPrefix? { model.prefix(.shows, key) }
        /// Types a prefix into the box of a row, and says whether the launcher took it.
        private func type(_ model: SettingsModel, _ key: String, _ text: String) async -> Bool {
            var answer: Bool?
            model.setPrefix(key, text) { answer = $0 }
            _ = await wait(8) { answer != nil }
            return answer ?? false
        }
        @Test func eachRowOfTheListCanHaveAPrefix() async {
            let model = await model()
            let with = model.launcher.rows.filter { prefix(model, $0.setting.key) != nil }.map(\.setting.key)
            #expect(Set(model.launcher.rows.map(\.setting.key)).subtracting(with) == ["before", "labels", "footer"])  // these are no rows
            #expect(with.allSatisfy { prefix(model, $0) == LauncherPrefix() })
            // A kind that a later launcher adds is missed here first.
            let kinds = Set(model.launcher.rows.compactMap(\.prefix).filter { $0.count == 2 }.map { $0[1] })
            #expect(kinds == Set(model.launcher.section(["prefix"]).filter { $0.value is String }.keys))
        }
        @Test func aPrefixIsWrittenAndClearedAgain() async {
            let model = await model()
            #expect(await type(model, "links", "/ ") && prefix(model, "links")?.text == "/")  // the space at the end is a slip
            #expect(home.text("thyra/config.toml") == "hotkey = \"alt+d\"\n\n[prefix]\nlinks = \"/\"\n")
            model.undo()
            #expect(await wait(8) { prefix(model, "links") == LauncherPrefix() })
            #expect(await type(model, "links", "/"))
            #expect(await type(model, "links", ""))
            #expect(home.text("thyra/config.toml")?.contains("links") == false && prefix(model, "links") == LauncherPrefix())
        }
        /// They are your own commands as well, so they are behind that prefix until they have one themselves.
        @Test func theBarsCommandsHaveTheirOwnPrefix() async {
            let model = await model("[prefix]\nown_commands = \">\"\n")
            #expect(prefix(model, "bar") == LauncherPrefix(otherwise: ">") && prefix(model, "own")?.text == ">")
            #expect(await type(model, "bar", ";"))
            #expect(model.launcher.table.get(["prefix", "commands", bars]) as? String == ";")
            #expect(prefix(model, "bar")?.text == ";")
            #expect(await type(model, "music", "m"))
            #expect(model.launcher.table.get(["prefix", "commands", "spotify:"]) as? String == "m")
        }
        @Test func twoRowsMayShareAPrefixAndSaySo() async {
            let model = await model("[prefix]\nlinks = \"B\"\n")
            #expect(await type(model, "brew", "b"))
            #expect(prefix(model, "brew")?.shares == ["Saved links"] && prefix(model, "links")?.shares == ["Homebrew packages"])
            #expect(prefix(model, "files")?.shares == [])
        }
        /// The launcher knows what can't work, and its reason is the one that is shown.
        @Test func whatCannotWorkIsRefusedWithTheReason() async {
            let model = await model("[prefix]\nlinks = \"/\"\n")
            for wrong in ["-", "2", "("] {
                #expect(await type(model, "links", wrong) == false && prefix(model, "links")?.text == "/", "\(wrong)")
                #expect(model.note == "Nothing was changed. \"\(wrong)\" can't be the prefix of Saved links: a sum can begin like that.")
            }
            #expect(home.text("thyra/config.toml") == "[prefix]\nlinks = \"/\"\n" && !model.canUndo)
        }
        @Test func searchFindsThePrefixes() async {
            let model = await model()
            let found = model.find("prefix").found.flatMap(\.items).filter { $0.t == .shows }
            #expect(found.count > 5 && found.allSatisfy { prefix(model, $0.s.key) != nil })
            #expect(model.find("prefix saved links").found.first?.items.first?.s.key == "links")
        }

        // MARK: finding them
        @Test func searchFindsThemOnTheirPart() async {
            let model = await model()
            for (words, key) in [("games", "games"), ("coding agents", "rex"), ("labels", "labels"), ("sums", "sums"), ("fallback", "last")] {
                let found = model.find(words).found.filter { $0.open == "launcher.what it shows" }.flatMap(\.items)
                #expect(found.contains { $0.s.key == key && $0.t == .shows }, "\(words)")
            }
            model.open("launcher.what it shows")
            #expect(model.page == "launcher" && model.launcherPart == Launcher.parts[0])
            #expect(model.change("games on") == nil && isOn(model, "games") == false)  // the bar's own line of text is for the bar
        }
        /// Two switches for one thing on the same page would only ask which one counts.
        @Test func nothingStandsTwiceOnThePage() async {
            let launcher = await model().launcher
            for (path, key) in [(["search"], "expanded"), (["appearance"], "footer"), (["show"], "apps")] {
                #expect(!launcher.settings(path).contains { $0.key == key }, "\(key)")
            }
            #expect(launcher.settings(["show"]).map(\.key) == ["hide"])
        }
    }
}
