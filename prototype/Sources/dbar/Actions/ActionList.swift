import AppKit

/// All actions with a name. A new one is one more line here.
extension Actions {
    static let panels = [
        ("calendar", "Open the calendar"), ("control", "Open the control center"), ("music", "Open the music panel"), ("wifi", "Open the Wi-Fi panel"),
        ("bluetooth", "Open the Bluetooth panel"), ("volume", "Open the volume panel"), ("brightness", "Open the brightness panel"),
        ("microphone", "Open the microphone panel"), ("battery", "Open the battery panel"), ("session", "Open the session menu"),
        ("shelf", "Open the file shelf"), ("control.sound", "Open the sound page"), ("control.notifications", "Open the notifications"),
        ("control.system", "Open the system page"), ("control.weather", "Open the weather page"), ("script", "Open its own panel"),
        ("bar", "Open the bar’s menu"),
    ]

    static let music = [
        Action(name: "music.toggle", title: "Play or pause") { MusicSource.shared.toggle() },
        Action(name: "music.next", title: "Next song") { MusicSource.shared.next() },
        Action(name: "music.previous", title: "Previous song") { MusicSource.shared.previous() },
        Action(name: "music.open", title: "Open the music app") { MusicSource.shared.openApp() },
    ]

    static let levels = [
        Action(name: "volume.up", title: "Volume up") { SoundSource.output.fresh { $0.nudge(0.04) } },
        Action(name: "volume.down", title: "Volume down") { SoundSource.output.fresh { $0.nudge(-0.04) } },
        Action(name: "volume.mute", title: "Mute") { SoundSource.output.fresh { $0.toggleMute() } },
        Action(name: "microphone.mute", title: "Mute the microphone") { SoundSource.input.fresh { $0.toggleMute() } },
        Action(name: "brightness.up", title: "Brightness up") { BrightnessSource.shared.fresh { $0.nudge(0.04) } },
        Action(name: "brightness.down", title: "Brightness down") { BrightnessSource.shared.fresh { $0.nudge(-0.04) } },
    ]

    static let workspaces = [
        Action(name: "workspace.next", title: "Next workspace") { WorkspaceSource.go(.next) },
        Action(name: "workspace.prev", title: "Previous workspace") { WorkspaceSource.go(.previous) },
        Action(name: "workspace.back", title: "Last used workspace") { WorkspaceSource.go(.back) },
    ]

    static let connections = [
        Action(name: "wifi.toggle", title: "Wi-Fi on or off") { WifiSource.shared.toggle() },
        Action(name: "bluetooth.toggle", title: "Bluetooth on or off") { BluetoothSource.shared.fresh { $0.toggle() } },
        page("microphone.access", "Choose who may use the microphone", "com.apple.settings.PrivacySecurity.extension?Privacy_Microphone"),
        page("camera.access", "Choose who may use the camera", "com.apple.settings.PrivacySecurity.extension?Privacy_Camera"),
        page("app_volume.access", "Allow a volume for each app", "com.apple.settings.PrivacySecurity.extension?Privacy_AudioCapture"),
        page("screen.settings", "Open display settings", "com.apple.Displays-Settings.extension"),
        page("wifi.settings", "Open Wi-Fi settings", "com.apple.wifi-settings-extension"),
        page("bluetooth.settings", "Open Bluetooth settings", "com.apple.BluetoothSettings"),
        page("battery.settings", "Open battery settings", "com.apple.Battery-Settings.extension"),
        page("volume.settings", "Open sound settings", "com.apple.Sound-Settings.extension"),
    ]

    static let screen = [
        Action(name: "dark_mode.toggle", title: "Dark mode on or off") { ScreenSource.shared.toggleDark() },
        Action(name: "night_light.toggle", title: "Night Shift on or off") { ScreenSource.shared.toggleWarm() },
        Action(name: "true_tone.toggle", title: "True Tone on or off") { ScreenSource.shared.toggleTrueTone() },
        Action(name: "wallpaper.next", title: "Next wallpaper") { Bridges.current.bar(.wallpaper) },
        Action(name: "awake.toggle", title: "Keep the Mac awake") { Bridges.current.bar(.awake) },
        Action(name: "lid.toggle", title: "Keep running with the lid closed") { Bridges.current.bar(.lid) },
        Action(name: "screenshot.open", title: "Take a screenshot or recording") {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
        },
    ]

    static let notes = [
        Action(name: "notifications.quiet", title: "Do not disturb on or off") { Bridges.current.note(.quiet(!NoteSource.shared.quiet), nil) },
        Action(name: "notifications.clear", title: "Clear all notifications") { Bridges.current.note(.clear, nil) },
    ]

    static let session = [
        Action(name: "session.lock", title: "Lock the screen") { Session.lock() },
        Action(name: "session.sleep", title: "Put the Mac to sleep", personal: true) { Session.sleep() },
        Action(name: "session.logout", title: "Log out", personal: true) { Session.ask(.logOut) },
        Action(name: "session.restart", title: "Restart", personal: true) { Session.ask(.restart) },
        Action(name: "session.shutdown", title: "Shut down", personal: true) { Session.ask(.shutDown) },
    ]

    static let system = [
        Action(name: "raymarch.open", title: "Open the launcher") { if let keys = Raymarch.hotkey { Keys.press(keys) } },
        Action(name: "mac.about", title: "About This Mac") { openApp("/System/Library/CoreServices/Applications/About This Mac.app") },
        Action(name: "mac.settings", title: "Open System Settings") { openApp("/System/Applications/System Settings.app") },
        Action(name: "apple_menu.toggle", title: "Keep Apple’s menu bar away, or not") { Bridges.current.bar(.appleMenu) },
        Action(name: "omniwm_room.toggle", title: "Keep OmniWM clear of the bar, or not") { Bridges.current.bar(.omniwmRoom) },
        Action(name: "bar.next", title: "Next saved bar") { Bridges.current.bar(.next) },
        Action(name: "bar.toggle", title: "Hide or show the bar") { Bridges.current.bar(.toggle) },
        Action(name: "bar.reload", title: "Reload the bar", listed: false) { Bridges.current.bar(.reload) },
        Action(name: "bar.config", title: "Edit the settings file", listed: false) { Bridges.current.bar(.config) },
        Action(name: "bar.quit", title: "Quit dbar", listed: false, personal: true) { Bridges.current.bar(.quit) },
    ]

    private static func page(_ name: String, _ title: String, _ id: String) -> Action {
        Action(name: name, title: title, listed: false) { SystemSettings.open(id) }
    }

    /// What the settings app offers for a click.
    static let choices: [(name: String, title: String)] = {
        var list: [(name: String, title: String)] = [("none", "Nothing")]
        list += panels.map { ("panel." + $0.0, $0.1) }
        list += all.filter(\.listed).map { ($0.name, $0.title) }
        return list + [("settings.open", "Open bar settings")]
    }()
}

protocol Fresh: Source {}
extension Source: Fresh {}
extension Fresh {
    /// Acts on the real state, also when nothing on screen has kept this source up to date.
    func fresh(_ act: @escaping (Self) -> Void) {
        guard !running else {
            act(self)
            return
        }
        turn(on: true)
        act(self)
        turn(on: false)
    }
}
private func openApp(_ path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
