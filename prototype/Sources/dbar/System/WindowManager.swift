import AppKit

/// A window manager dbar knows: its app, its command and where it keeps its settings.
struct WindowManager: Equatable {
    let app: String, tool: String, settings: String

    /// The first one that is on this Mac is used.
    static let known = [
        WindowManager(app: "dev.galene.Galene", tool: "galenectl", settings: "~/.config/galene/settings.luau"),
        WindowManager(app: "com.barut.OmniWM", tool: "omniwmctl", settings: "~/.config/omniwm/settings.luau"),
    ]
    /// Where the command is, when it is installed.
    var command: String? { ["/opt/homebrew/bin/", "/usr/local/bin/"].map { $0 + tool }.first(where: FileManager.default.isExecutableFile) }
    var isHere: Bool { command != nil || FileManager.default.fileExists(atPath: HomeFolder.full(settings).path) }

    static var inUse: WindowManager? { known.first(where: \.isHere) }
}
