import Foundation
import Testing

@testable import Kalon

/// The project's own folder, and a temporary settings folder that goes away with the test.
enum Project {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let store = folder.appendingPathComponent("store")
    /// The tests run outside the app, so they say where the lists of settings are. Whoever comes first reads them for all.
    static let ready: Bool = {
        signal(SIGPIPE, SIG_IGN)  // as in the app: a helper that stops listening must not end the tests
        HomeFolder.path = UsingTheHomeFolder.nowhere
        LauncherApp.home = URL(fileURLWithPath: UsingTheHomeFolder.nowhere + "/launcher")
        if FileManager.default.fileExists(atPath: builtLauncher.path) { LauncherApp.app = builtLauncher }
        SettingsList.file = folder.appendingPathComponent("Resources/settings.toml")
        SettingsList.launcherFile = folder.appendingPathComponent("Resources/launcher.toml")
        return SettingsList.all.count > 80
    }()
    /// The launcher as its own project beside this one built it, so that the tests need nothing installed.
    private static let builtLauncher = folder.deletingLastPathComponent().appendingPathComponent("Thyra/.build/Thyra.app")
    /// Some tests ask the launcher itself. Where there is none they are skipped, and the test run says so.
    static var hasLauncher: Bool { ready && LauncherApp.program != nil }
}
/// Tests that move the home folder take turns, and none of them ever sees the person's own.
@Suite(.serialized) struct UsingTheHomeFolder {
    static let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-test-home").path
    @Test func neverTheRealOne() { #expect(Project.ready && HomeFolder.path != HomeFolder.real) }
    /// A hidden copy wrote its pictures of the icons over those of the bar in use.
    @MainActor @Test func whatIsKeptMovesAlong() {
        #expect(Project.ready)
        for file in [MenuBarArt.folder, WeatherSource.file, HomeFolder.cache] {
            #expect(MenuBarArt.elsewhere != nil || file.path.hasPrefix(HomeFolder.path + "/Library/Caches/Kalon"), "\(file.path)")
        }
    }
}
final class Home {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-test-\(UUID().uuidString)")
    var file: URL { folder.appendingPathComponent("kalon.toml") }
    init(_ text: String? = nil) {
        #expect(Project.ready)
        if let text { write(text) }
    }
    deinit { try? FileManager.default.removeItem(at: folder) }
    func write(_ text: String, to path: String = "kalon.toml") {
        let url = folder.appendingPathComponent(path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: url)
    }
    func text(_ path: String = "kalon.toml") -> String? { try? String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8) }
    func config(_ text: String) throws -> Config { Config(user: try Toml(text), dir: folder) }
}
