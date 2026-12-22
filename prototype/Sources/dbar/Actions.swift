import AppKit

/// Every click, scroll and button goes through here. A known name runs a built-in action; anything else is a shell command.
enum Actions {
    static let defaults: [String: [String: String]] = [
        "workspaces": ["scroll_up": "workspace.prev", "scroll_down": "workspace.next"],
        "music": ["click": "panel.music", "right_click": "music.next", "middle_click": "music.toggle", "scroll_up": "volume.up", "scroll_down": "volume.down"],
        "clock": ["click": "panel.calendar"], "battery": ["click": "panel.battery"],
        "wifi": ["click": "panel.wifi", "right_click": "wifi.settings"], "bluetooth": ["click": "panel.bluetooth", "right_click": "bluetooth.settings"],
        "volume": ["click": "panel.volume", "right_click": "volume.mute", "scroll_up": "volume.up", "scroll_down": "volume.down"],
        "brightness": ["click": "panel.brightness", "scroll_up": "brightness.up", "scroll_down": "brightness.down"],
        "control": ["click": "panel.control"], "privacy": ["click": "panel.microphone"], "script": ["click": "panel.script"], "extension": ["click": "panel.script"]]

    /// Shown in the settings app; anything else is a command of your own.
    static let named: [(String, String)] = [("none", "Nothing"), ("panel.calendar", "Open the calendar"), ("panel.control", "Open the control center"), ("panel.music", "Open the music panel"), ("panel.wifi", "Open the Wi-Fi panel"), ("panel.bluetooth", "Open the Bluetooth panel"), ("panel.volume", "Open the volume panel"), ("panel.brightness", "Open the brightness panel"), ("panel.microphone", "Open the microphone panel"), ("panel.battery", "Open the battery panel"), ("panel.script", "Open its own panel"), ("music.toggle", "Play or pause"), ("music.next", "Next song"), ("music.previous", "Previous song"), ("music.open", "Open the music app"), ("volume.up", "Volume up"), ("volume.down", "Volume down"), ("volume.mute", "Mute"), ("brightness.up", "Brightness up"), ("brightness.down", "Brightness down"), ("workspace.next", "Next workspace"), ("workspace.prev", "Previous workspace"), ("workspace.back", "Last used workspace"), ("wifi.toggle", "Wi-Fi on or off"), ("bluetooth.toggle", "Bluetooth on or off"), ("settings.open", "Open bar settings")]

    /// Presses a shortcut such as "alt+d", to reach any launcher or app that listens for one.
    static func press(_ keys: String) {
        let parts = keys.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }; guard let key = parts.last else { return }
        let codes: [String: CGKeyCode] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "return": 36, "l": 37, "j": 38, "k": 40, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "escape": 53, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111]
        let mods: [String: CGEventFlags] = ["cmd": .maskCommand, "command": .maskCommand, "alt": .maskAlternate, "opt": .maskAlternate, "option": .maskAlternate, "ctrl": .maskControl, "control": .maskControl, "shift": .maskShift]
        guard let code = codes[key] else { return }
        var flags = CGEventFlags(); for p in parts.dropLast() { if let m = mods[p] { flags.insert(m) } }
        for down in [true, false] { let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: down); e?.flags = flags; e?.post(tap: .cghidEventTap) }
    }

    static func perform(_ action: String, from view: NSView? = nil, widget: String? = nil, value: Double? = nil) {
        guard let app = AppDelegate.shared else { return }
        let omni = WorkspaceSource.tool, v = Store.shared.volume
        func settings(_ pane: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(pane)")!) }
        switch action {
        case "none", "": break
        case "workspace.next": run(omni, ["command", "switch-workspace", "next"])
        case "workspace.prev": run(omni, ["command", "switch-workspace", "prev"])
        case "workspace.back": run(omni, ["command", "switch-workspace", "back-and-forth"])
        case "music.toggle": MusicSource.send(2)
        case "music.next": MusicSource.send(4)
        case "music.previous": MusicSource.send(5)
        case "music.open": if let b = Store.shared.music?.bundle, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) { NSWorkspace.shared.open(u) }
        case "volume.up": VolumeSource.shared.set(v + 0.04)
        case "volume.down": VolumeSource.shared.set(v - 0.04)
        case "volume.mute": VolumeSource.shared.mute(!Store.shared.muted)
        case "brightness.up": BrightnessSource.shared.set(Store.shared.brightness + 0.04)
        case "brightness.down": BrightnessSource.shared.set(Store.shared.brightness - 0.04)
        case "wifi.toggle": WifiSource.shared.toggle()
        case "wifi.settings": settings("com.apple.wifi-settings-extension")
        case "bluetooth.toggle": BluetoothSource.shared.toggle()
        case "bluetooth.settings": settings("com.apple.BluetoothSettings")
        case "battery.settings": settings("com.apple.Battery-Settings.extension")
        case "volume.settings": settings("com.apple.Sound-Settings.extension")
        case "bar.toggle": app.hidden.toggle(); if app.hidden { app.panels.close() }; app.bars.forEach { app.hidden ? $0.window_.orderOut(nil) : $0.window_.orderFrontRegardless() }
        case "raymarch.open": if let k = Raymarch.hotkey { press(k) }
        case "bar.reload": app.reload(restart: true)
        case "bar.config": NSWorkspace.shared.open(app.configFile)
        case "bar.quit": NSApp.terminate(nil)
        default:
            let parts = action.split(separator: ".").map(String.init)
            if action.hasPrefix("keys.") { press(String(action.dropFirst(5))) }
            else if action.hasPrefix("send.") { if let w = widget { Sources.shared.send(w, String(action.dropFirst(5)), value) } }
            else if action.hasPrefix("settings.") { app.panels.close(); app.openSettings(String(action.dropFirst(9))) }
            else if action.hasPrefix("tray.") { app.bars.first?.openTray(String(action.dropFirst(5))) }
            else if parts.count == 4, parts[0] == "debug" { app.bars.first?.click(parts[1], at: Double(parts[2]) ?? 50, button: parts[3]) }
            else if parts.count == 2, parts[0] == "workspace", Int(parts[1]) != nil { run(omni, ["command", "switch-workspace", "anywhere", parts[1]]) }
            else if parts.count == 2, parts[0] == "panel" { app.panels.toggle(parts[1], from: view, widget: widget) }
            else if parts.count == 3, parts[0] == "bar", ["position", "look", "colors"].contains(parts[1]) {
                // Only names that exist: this also arrives from other programs.
                let n = parts[2]
                switch parts[1] {
                case "position": if ["top", "bottom", "left", "right"].contains(n) { app.change(["bar"], "position", n) }
                case "look": if Store.fetch("looks/\(n).toml", into: app.config.dir) { app.change(["bar"], "look", n) }
                default: if n == "wallpaper" || Store.fetch("palettes/\(n).json", into: app.config.dir) { app.change(["theme"], "source", n) }
                }
            } else {
                run("/bin/sh", ["-c", "cd '\(app.config.dir.path)' && \(action)"]) { _ in if let w = widget { Sources.shared.refresh(script: w) } }
            }
        }
    }
}
