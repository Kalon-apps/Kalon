import AppKit

// One program with several jobs. Which one depends on how it was started.
signal(SIGPIPE, SIG_IGN)  // a helper that stops listening must not end dbar

let words = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? { words.firstIndex(of: name).flatMap { words.indices.contains($0 + 1) ? words[$0 + 1] : nil } }
let isSettingsApp = Bundle.main.bundleIdentifier == "dev.dbar.settings"

/// The file given, or the one the running bar uses, or the usual place.
let settingsFile: URL = {
    if let given = option("--config") { return URL(fileURLWithPath: given) }
    let used = UserDefaults(suiteName: "dev.dbar.shared")?.string(forKey: "config").flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
    return URL(fileURLWithPath: used ?? NSHomeDirectory() + "/.config/dbar/dbar.toml")
}()

switch words.first {
case "do", "push", "notify":
    Command.send(words)
    exit(0)
case "--mixer": Mixer.main()
case "draw-icons":
    MenuBarArt.drawAll(Array(words.dropFirst()))
    exit(0)
case "theme":
    if let home = option("--home") { HomeFolder.path = home }
    ThemeJob.main(settingsFile, wallpaper: option("--wallpaper"))
case "settings-list":
    print(SettingsList.reference(), terminator: "")
    exit(0)
case "raymarch" where isSettingsApp && words.count == 2:
    let model = SettingsModel(file: URL(fileURLWithPath: "/dev/null/none"))
    model.raymarch(words[1] == "on")
    print(model.note ?? (Raymarch.connected(model.store) ? "connected" : "not connected"))
    exit(0)
default: break
}

if isSettingsApp { SettingsApp.main(settingsFile, page: option("--page") ?? "open") }

let app = NSApplication.shared
let delegate: NSApplicationDelegate = words.contains("--panels") ? PanelApp(file: settingsFile) : BarApp(file: settingsFile)
app.setActivationPolicy(.accessory)
app.delegate = delegate
if delegate is BarApp {
    if let rehearsal = option("--do") {
        Rehearsal.play(rehearsal)
    } else {
        UserDefaults(suiteName: "dev.dbar.shared")?.set(settingsFile.path, forKey: "config")
    }
}
app.run()
