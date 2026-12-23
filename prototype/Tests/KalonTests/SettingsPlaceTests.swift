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
        /// A check runs with a copy of the settings. The person's own programs must not follow it there.
        @Test func aHiddenRunLeavesTheRecordAlone() throws {
            let record = try #require(UserDefaults(suiteName: home.folder.appendingPathComponent("record").path))
            SettingsPlace.remember(home.file, hidden: true, in: record)
            #expect(record.string(forKey: "config") == nil)
            SettingsPlace.remember(home.file, hidden: false, in: record)
            #expect(record.string(forKey: "config") == home.file.path)
            SettingsPlace.remember(URL(fileURLWithPath: "/copy/kalon.toml"), hidden: true, in: record)
            #expect(record.string(forKey: "config") == home.file.path)
        }
    }
}
