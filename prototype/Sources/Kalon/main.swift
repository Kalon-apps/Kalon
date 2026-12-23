import AppKit

// One program with several jobs. Which one depends on how it was started.
signal(SIGPIPE, SIG_IGN)  // a helper that stops listening must not end Kalon

let words = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? { words.firstIndex(of: name).flatMap { words.indices.contains($0 + 1) ? words[$0 + 1] : nil } }
/// The words that are not about which settings file to use.
let asked = words.indices.filter { words[$0] != "--config" && ($0 == 0 || words[$0 - 1] != "--config") }.map { words[$0] }
let isSettingsApp = Bundle.main.bundleIdentifier == "dev.kalon.Settings"

/// The file given, or the one the running bar uses, or the usual place.
let settingsFile: URL = {
    if let given = option("--config") { return URL(fileURLWithPath: given) }
    let used = UserDefaults(suiteName: "dev.kalon.shared")?.string(forKey: "config").flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
    return URL(fileURLWithPath: used ?? NSHomeDirectory() + "/.config/kalon/kalon.toml")
}()

switch asked.first {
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
// "wallpaper next", "wallpaper PICTURE", or the picture alone: that is all the wallpaper picker of another program gives.
case let word? where word == "wallpaper" && asked.count == 2 || word.hasPrefix("/"):
    do {
        if asked.last == "next" { try ThemeJob.useNextWallpaper(settingsFile) } else { try ThemeJob.use(wallpaper: URL(fileURLWithPath: asked.last!)) }
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
    exit(0)
case "shrink":
    let program = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/kalon-shrink").path
    var given: [UnsafeMutablePointer<CChar>?] = [strdup(program)] + words.dropFirst().map { strdup($0) } + [nil]
    execv(program, &given)
    exit(1)
case "settings-list":
    print(SettingsList.reference(), terminator: "")
    exit(0)
case "launcher" where isSettingsApp && asked.count == 2:
    let model = SettingsModel(file: settingsFile)
    model.launcherCommands(asked[1] == "on")
    print(model.note ?? (LauncherCommands.connected(model.store) ? "connected" : "not connected"))
    exit(0)
// "set bar.gap 12" and "change top gap 20". Whatever a line of text cannot do is shown in the Settings app.
case "set" where isSettingsApp && asked.count > 1, "change" where isSettingsApp && asked.count > 1:
    let model = SettingsModel(file: settingsFile)
    let rest = asked.dropFirst().joined(separator: " ")
    if let said = asked[0] == "set" ? model.set(asked[1], to: asked.dropFirst(2).joined(separator: " ")) : model.change(rest) {
        print(said)
    } else {
        let place =
            asked[0] == "set" ? model.everywhere.first { spot in spot.settings.contains { SettingsModel.address($0, spot.target) == asked[1] } }?.open : nil
        Command.send(["do", "settings." + (place ?? "find." + rest)])
        print("Opened in Settings.")
    }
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
        UserDefaults(suiteName: "dev.kalon.shared")?.set(settingsFile.path, forKey: "config")
    }
}
app.run()
