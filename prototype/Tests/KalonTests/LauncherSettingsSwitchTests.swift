import Foundation
import Testing

@testable import Kalon

extension UsingTheHomeFolder {
    /// A command for every single setting fills the launcher's list with things nobody looks for. So they come only when asked for.
    @MainActor @Suite struct SettingsInTheLauncher {
        private let home = Home("[bar]\nleft = [\"clock\"]\n")
        /// The model with the launcher's folder in a place of its own.
        private func with(_ work: (SettingsModel, (String) -> Int) throws -> Void) rethrows {
            let before = LauncherApp.home
            LauncherApp.home = home.file.deletingLastPathComponent().appendingPathComponent("launcher-\(UUID().uuidString)")
            defer { LauncherApp.home = before }
            let model = SettingsModel(file: home.file)
            model.store = Project.store
            try? FileManager.default.createDirectory(at: LauncherApp.home, withIntermediateDirectories: true)
            try? "".write(to: LauncherApp.file, atomically: true, encoding: .utf8)
            try work(model) { start in
                let all = (try? FileManager.default.contentsOfDirectory(atPath: LauncherCommands.folder.path)) ?? []
                return all.filter { $0.hasPrefix(start) }.count
            }
        }

        @Test func onlyWhatTheBarCanDoComesByItself() {
            with { model, count in
                model.launcherCommands(true)
                #expect(count("kalon-do-") > 50 && count("kalon-set-") == 0)
                #expect(count("kalon-change") == 1)  // any setting can still be changed by typing it
            }
        }
        @Test func theSwitchAddsThemAndTakesThemAway() throws {
            try with { model, count in
                model.launcherCommands(true)
                let actions = count("kalon-do-")
                func one() throws -> AddOn { try #require(model.addOns.first { $0.id == "bar-settings" }) }
                #expect(try !model.isOn(one()))
                try model.turn(one(), on: true)
                #expect(try model.isOn(one()) && count("kalon-set-") > 50 && count("kalon-do-") == actions)
                model.launcherCommands(true)  // as it is done after each start
                #expect(count("kalon-set-") > 50)
                try model.turn(one(), on: false)
                #expect(try !model.isOn(one()) && count("kalon-set-") == 0 && count("kalon-do-") == actions)
            }
        }
        /// They need the others: without those nothing of the bar is in the launcher.
        @Test func itBringsTheOtherCommandsAlong() throws {
            try with { model, count in
                let settings = try #require(model.addOns.first { $0.id == "bar-settings" })
                let actions = try #require(model.addOns.first { $0.id == "bar-commands" })
                model.turn(settings, on: true)
                #expect(model.isOn(actions) && count("kalon-set-") > 50)
                model.turn(actions, on: false)
                #expect(!model.isOn(settings) && count("kalon-") == 0)
            }
        }
    }
}
