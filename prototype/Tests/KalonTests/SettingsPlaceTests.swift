import Foundation
import Testing

@testable import Kalon

/// The usual place lies in the home folder, so these take turns with the tests that move it.
extension UsingTheHomeFolder {
    /// Started from the Applications folder or at login, nobody says which settings file is meant.
    @Suite struct WhichSettingsFile {
        private let home = Home("")
        private var usual: String { HomeFolder.path + "/.config/kalon/kalon.toml" }

        @Test func theOneThatIsGivenAlwaysWins() {
            #expect(SettingsPlace.file(given: "/a/b.toml", isBar: true, lastUsed: home.file.path).path == "/a/b.toml")
            #expect(SettingsPlace.file(given: "/a/b.toml", isBar: false, lastUsed: home.file.path).path == "/a/b.toml")
        }
        /// Otherwise a bar that was tried out with other settings once would come back with them at the next login.
        @Test func theBarItselfTakesTheUsualOne() {
            #expect(SettingsPlace.file(given: nil, isBar: true, lastUsed: home.file.path).path == usual)
        }
        @Test func theSettingsAppAndTheCommandsFollowTheBar() {
            #expect(SettingsPlace.file(given: nil, isBar: false, lastUsed: home.file.path).path == home.file.path)
            #expect(SettingsPlace.file(given: nil, isBar: false, lastUsed: "/no/such/file.toml").path == usual)
            #expect(SettingsPlace.file(given: nil, isBar: false, lastUsed: nil).path == usual)
        }
    }
}
