import Foundation

/// Which settings file is meant. The looks, palettes, extensions, saved bars and themes lie beside it.
enum SettingsPlace {
    static var usual: URL { HomeFolder.full("~/.config/kalon/kalon.toml") }
    /// The bar tells the other programs here which file it uses.
    static let shared = UserDefaults(suiteName: "dev.kalon.shared")
    static var lastUsed: String? { shared?.string(forKey: "config") }

    /// The bar itself takes the usual one, so that it is the same at every login, whatever was tried out in between.
    /// The settings app and the commands follow the bar that was started last.
    static func file(given: String?, isBar: Bool, lastUsed: String?) -> URL {
        if let given { return URL(fileURLWithPath: given) }
        guard !isBar, let lastUsed, FileManager.default.fileExists(atPath: lastUsed) else { return usual }
        return URL(fileURLWithPath: lastUsed)
    }
    /// A hidden run uses a copy of the settings, which is gone again soon. Nobody may follow it there.
    static func remember(_ file: URL, hidden: Bool = Rehearsal.quiet, in record: UserDefaults? = shared) {
        if !hidden { record?.set(file.path, forKey: "config") }
    }
}
