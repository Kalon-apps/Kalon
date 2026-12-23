import Foundation
import Testing

@testable import Kalon

extension TheLauncherFile {
    /// How the bar finds and opens the launcher. No key is pressed here: without a settings file there is none to press.
    @Suite(.serialized) @MainActor struct FindingTheLauncher {
        private let home = Home("")
        init() { LauncherApp.home = home.folder.appendingPathComponent(LauncherApp.word) }
        private func hotkey(_ text: String) -> String? {
            home.write(text, to: "thyra/config.toml")
            return LauncherApp.hotkey
        }
        @Test func itsShortcutComesFromItsOwnFile() {
            #expect(LauncherApp.hotkey == nil && !LauncherApp.installed)
            #expect(hotkey("# first\n  hotkey = \"ctrl+space\"  # mine\n") == "ctrl+space" && LauncherApp.installed)
        }
        /// The launcher uses alt+space then. The colour picker has a hotkey too, and that is another one.
        @Test func aFileThatDoesNotSayMeansTheUsualShortcut() {
            #expect(hotkey("[color_picker]\nhotkey = \"alt+c\"\n") == "alt+space")
        }
        /// A click set up when the launcher was another one still opens the launcher.
        @Test func theOldNameOfTheActionStillWorks() throws {
            #expect(Actions.isNamed("launcher.open") && Actions.isNamed("raymarch.open"))
            #expect(try Home().config("[widget.clock]\nclick = \"raymarch.open\"\n").problems.isEmpty)
            #expect(Actions.perform("raymarch.open", by: .stranger))
            #expect(Actions.choice("raymarch.open")?.name == "launcher.open" && !Actions.choices.contains { $0.name.contains("raymarch") })
        }
    }
}
