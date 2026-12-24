import AppKit

/// A window manager Kalon knows: its app, its command and where it keeps its settings.
struct WindowManager: Equatable {
    let app: String, tool: String, settings: String

    /// The first one that is on this Mac is used while none of them is running.
    static let known = [
        WindowManager(app: "dev.galene.Galene", tool: "galenectl", settings: "~/.config/galene"),
        WindowManager(app: "com.barut.OmniWM", tool: "omniwmctl", settings: "~/.config/omniwm"),
    ]
    /// The copy someone builds to try changes out is an app of its own, with its own settings.
    private var testCopy: WindowManager { WindowManager(app: app + ".dev", tool: tool, settings: settings + "-dev") }

    /// Where the command is, when it is installed.
    var command: String? { ["/opt/homebrew/bin/", "/usr/local/bin/"].map { $0 + tool }.first(where: FileManager.default.isExecutableFile) }
    /// Where the settings are, or will be.
    var file: URL { HomeFolder.full(settings + "/settings.luau") }
    var isHere: Bool { command != nil || FileManager.default.fileExists(atPath: file.path) }

    static var running: [String] { NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier) }
    static func inUse(running: [String] = running, isHere: (WindowManager) -> Bool = \.isHere) -> WindowManager? {
        known.flatMap { [$0, $0.testCopy] }.first { running.contains($0.app) } ?? known.first(where: isHere)
    }
    /// Whether an app is Galene, or the test copy of it.
    static func isGalene(_ app: String?) -> Bool { inUse(running: [app ?? ""], isHere: { _ in false })?.tool == "galenectl" }
    static func isOne(_ app: NSRunningApplication) -> Bool { inUse(running: [app.bundleIdentifier ?? ""], isHere: { _ in false }) != nil }
}
