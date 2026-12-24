import AppKit

/// The launcher that goes with the bar: all its names, and where it is. Another launcher name is a change here and nowhere else.
/// Nothing depends on it. Without the launcher the bar does everything else.
enum LauncherApp {
    /// What people read.
    static let name = "Thyra"
    /// Its settings folder, its program, the first line of its command files, and what its Lua calls it.
    static let word = "thyra"
    static let bundle = "dev.thyra.Thyra"
    /// The page of the project. The settings app shows a button for it where the launcher is not installed.
    static let link: URL? = URL(string: "https://github.com/Kalon-apps/Thyra")
    /// What opens it when its file does not say.
    static let usualHotkey = "alt+space"

    /// Its settings folder.
    static var home = URL(fileURLWithPath: (ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? NSHomeDirectory() + "/.config") + "/" + word)
    static var file: URL { home.appendingPathComponent("config.toml") }
    static var installed: Bool { FileManager.default.fileExists(atPath: file.path) }

    /// Where the app is. Empty means that macOS is asked; the tests say it themselves.
    static var app: URL?
    private static var place: URL {
        app ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) ?? URL(fileURLWithPath: "/Applications/\(name).app")
    }
    static var program: String? {
        let path = place.appendingPathComponent("Contents/MacOS/" + word).path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }
    /// What the first lines of a command may say in the version that is installed. One without this list only knows what it always knew,
    /// and refuses a command that says more.
    static var commandKeys: Set<String> { commandKeys(of: place) }
    static func commandKeys(of app: URL) -> Set<String> {
        let said = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["ThyraCommandKeys"] as? String ?? ""
        return Set(said.split(separator: " ").map(String.init))
    }

    /// The shortcut that opens it, from its own settings.
    static var hotkey: String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        return (try? Toml.parse(text))?["hotkey"] as? String ?? usualHotkey
    }
}
