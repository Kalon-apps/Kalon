import Foundation
import Testing

@testable import dbar

extension UsingTheHomeFolder {
    /// A command for every single setting fills the launcher's list with things nobody looks for. So they come only when asked for.
    @MainActor @Suite struct SettingsInTheLauncher {
        private let home = Home("[bar]\nleft = [\"clock\"]\n")
        /// The model with the launcher's folder in a place of its own.
        private func with(_ work: (SettingsModel, (String) -> Int) throws -> Void) rethrows {
            let before = Raymarch.home
            Raymarch.home = home.file.deletingLastPathComponent().appendingPathComponent("raymarch-\(UUID().uuidString)")
            defer { Raymarch.home = before }
            let model = SettingsModel(file: home.file)
            model.store = Project.store
            try? FileManager.default.createDirectory(at: Raymarch.home, withIntermediateDirectories: true)
            try? "".write(to: Raymarch.home.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
            try work(model) { start in
                let all = (try? FileManager.default.contentsOfDirectory(atPath: Raymarch.home.appendingPathComponent("commands").path)) ?? []
                return all.filter { $0.hasPrefix(start) }.count
            }
        }

        @Test func onlyWhatTheBarCanDoComesByItself() {
            with { model, count in
                model.raymarch(true)
                #expect(count("dbar-do-") > 50 && count("dbar-set-") == 0)
                #expect(count("dbar-change") == 1)  // any setting can still be changed by typing it
            }
        }
        @Test func theSwitchAddsThemAndTakesThemAway() throws {
            try with { model, count in
                model.raymarch(true)
                let actions = count("dbar-do-")
                func one() throws -> AddOn { try #require(model.addOns.first { $0.id == "bar-settings" }) }
                #expect(try !model.isOn(one()))
                try model.turn(one(), on: true)
                #expect(try model.isOn(one()) && count("dbar-set-") > 50 && count("dbar-do-") == actions)
                model.raymarch(true)  // as it is done after each start
                #expect(count("dbar-set-") > 50)
                try model.turn(one(), on: false)
                #expect(try !model.isOn(one()) && count("dbar-set-") == 0 && count("dbar-do-") == actions)
            }
        }
        /// They need the others: without those nothing of the bar is in the launcher.
        @Test func itBringsTheOtherCommandsAlong() throws {
            try with { model, count in
                let settings = try #require(model.addOns.first { $0.id == "bar-settings" }), actions = try #require(model.addOns.first { $0.id == "bar-commands" })
                model.turn(settings, on: true)
                #expect(model.isOn(actions) && count("dbar-set-") > 50)
                model.turn(actions, on: false)
                #expect(!model.isOn(settings) && count("dbar-") == 0)
            }
        }
    }
}
