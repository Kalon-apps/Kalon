import Foundation
import Testing

@testable import Kalon

extension UsingTheHomeFolder {
    /// On a Mac without any app that can wear the colours, the page says so instead of showing a title with nothing below it.
    @MainActor @Suite struct NoAppToColour {
        @Test func isOnlySaidAfterLooking() async throws {
            let home = Home("[bar]\nleft = [\"clock\"]\n")
            let before = HomeFolder.path
            HomeFolder.path = home.folder.path
            defer { HomeFolder.path = before }
            let model = SettingsModel(file: home.file)
            model.store = Project.store
            let apps = ColoredApps()
            #expect(!apps.foundNone)  // not known yet, so the words do not flash up on every visit
            apps.look(model)
            for _ in 0..<100 where !apps.foundNone { try await Task.sleep(for: .milliseconds(20)) }
            #expect(apps.foundNone)
        }
    }
}
