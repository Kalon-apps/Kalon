import AppKit

/// All actions with a name. A new one is one more line here, and with that it is a command in the launcher too.
extension Actions {
    static let panels = [
        panel("calendar", "Open the calendar", "calendar", "month date"),
        panel("control", "Open the control center", "switch.2"),
        panel("music", "Open the music panel", "music.note.list", "now playing player"),
        panel("wifi", "Open the Wi-Fi panel", "wifi", "internet signal speed"),
        panel("bluetooth", "Open the Bluetooth panel", "antenna.radiowaves.left.and.right", "paired devices"),
        panel("volume", "Open the volume panel", "speaker.wave.2", "sound"),
        panel("brightness", "Open the brightness panel", "sun.max"),
        panel("microphone", "Open the microphone panel", "mic", "mic"),
        panel("battery", "Open the battery panel", "battery.75percent", "charge power"),
        panel("session", "Open the session menu", "power", "log out logout lock sleep restart shut down"),
        panel("shelf", "Open the file shelf", "tray", "notch held files"),
        panel("control.edit", "Edit the buttons of the control center", "pencil", "arrange add remove resize shortcuts"),
        panel("control.sound", "Open the sound page", "slider.vertical.3", "mixer app volume"),
        panel("control.screen", "Open the screen page", "display", "display"),
        panel("control.notifications", "Open the notifications", "bell", "notification center notification centre messages"),
        panel("control.system", "Open the system page", "cpu", "cpu processor memory ram disk network usage monitor"),
        panel("control.weather", "Open the weather page", "cloud.sun", "forecast temperature rain"),
        panel("script", "Open its own panel", launcher: false),  // whose, only a click on a widget can say
        panel("bar", "Open the bar’s menu", "filemenu.and.selection"),
    ]

    static let music = [
        Action(name: "music.toggle", title: "Play or pause", symbol: "playpause", words: "resume stop song") { MusicSource.shared.toggle() },
        Action(name: "music.next", title: "Next song", symbol: "forward.end", words: "skip song next track") { MusicSource.shared.next() },
        Action(name: "music.previous", title: "Previous song", symbol: "backward.end", words: "last song previous track") { MusicSource.shared.previous() },
        Action(name: "music.open", title: "Open the music app", symbol: "music.note", words: "player") { MusicSource.shared.openApp() },
    ]

    static let levels = [
        Action(name: "volume.up", title: "Volume up", symbol: "speaker.plus", words: "louder turn up") { SoundSource.output.fresh { $0.nudge(0.04) } },
        Action(name: "volume.down", title: "Volume down", symbol: "speaker.minus", words: "quieter softer turn down") {
            SoundSource.output.fresh { $0.nudge(-0.04) }
        },
        Action(name: "volume.mute", title: "Mute", symbol: "speaker.slash", words: "unmute sound speakers") { SoundSource.output.fresh { $0.toggleMute() } },
        Action(name: "microphone.mute", title: "Mute the microphone", symbol: "mic.slash", words: "unmute mic") { SoundSource.input.fresh { $0.toggleMute() } },
        Action(name: "brightness.up", title: "Brightness up", symbol: "sun.max", words: "brighter turn up") {
            BrightnessSource.shared.fresh { $0.nudge(0.04) }
        },
        Action(name: "brightness.down", title: "Brightness down", symbol: "sun.min", words: "dim darker turn down") {
            BrightnessSource.shared.fresh { $0.nudge(-0.04) }
        },
    ]

    static let workspaces = [
        Action(name: "workspace.next", title: "Next workspace", symbol: "arrow.right.square", words: "next desktop space") { WorkspaceSource.go(.next) },
        Action(name: "workspace.prev", title: "Previous workspace", symbol: "arrow.left.square", words: "previous desktop space") {
            WorkspaceSource.go(.previous)
        },
        Action(name: "workspace.back", title: "Last used workspace", symbol: "arrow.uturn.left.square", words: "last desktop space") {
            WorkspaceSource.go(.back)
        },
    ]

    static let connections = [
        Action(name: "wifi.toggle", title: "Wi-Fi on or off", symbol: "wifi", words: "wireless internet") { WifiSource.shared.toggle() },
        Action(name: "bluetooth.toggle", title: "Bluetooth on or off", symbol: "antenna.radiowaves.left.and.right", words: "wireless") {
            BluetoothSource.shared.fresh { $0.toggle() }
        },
        page("calendar.access", "Choose who may read your calendars", "com.apple.settings.PrivacySecurity.extension?Privacy_Calendars"),
        page("microphone.access", "Choose who may use the microphone", "com.apple.settings.PrivacySecurity.extension?Privacy_Microphone"),
        page(
            "screen_recording.access", "Choose who may record the screen", "com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"),
        page("camera.access", "Choose who may use the camera", "com.apple.settings.PrivacySecurity.extension?Privacy_Camera"),
        page("app_volume.access", "Allow a volume for each app", "com.apple.settings.PrivacySecurity.extension?Privacy_AudioCapture"),
        page("screen.settings", "Open display settings", "com.apple.Displays-Settings.extension"),
        page("wifi.settings", "Open Wi-Fi settings", "com.apple.wifi-settings-extension"),
        page("bluetooth.settings", "Open Bluetooth settings", "com.apple.BluetoothSettings"),
        page("battery.settings", "Open battery settings", "com.apple.Battery-Settings.extension"),
        page("volume.settings", "Open sound settings", "com.apple.Sound-Settings.extension"),
    ]

    static let screen = [
        Action(name: "dark_mode.toggle", title: "Dark mode on or off", symbol: "circle.lefthalf.filled", words: "light mode night mode appearance") {
            ScreenSource.shared.toggleDark()
        },
        Action(name: "night_light.toggle", title: "Night Shift on or off", symbol: "moon", words: "blue light filter warm") {
            ScreenSource.shared.toggleWarm()
        },
        Action(name: "true_tone.toggle", title: "True Tone on or off", symbol: "sun.haze", words: "white balance") { ScreenSource.shared.toggleTrueTone() },
        Action(name: "wallpaper.pick", title: "Pick a wallpaper", symbol: "photo.on.rectangle", words: "picker choose background") {
            Bridges.current.openPanel(PanelRequest.wallpapers, from: nil, widget: nil)
        },
        Action(name: "wallpaper.next", title: "Next wallpaper", symbol: "photo", words: "change wallpaper background picture") {
            Bridges.current.bar(.wallpaper)
        },
        Action(name: "awake.toggle", title: "Keep the Mac awake", symbol: "cup.and.saucer", words: "caffeine coffee stay awake no sleep") {
            Bridges.current.bar(.awake)
        },
        Action(name: "lid.toggle", title: "Keep running with the lid closed", symbol: "laptopcomputer", words: "clamshell no sleep") {
            Bridges.current.bar(.lid)
        },
        Action(name: "screenshot.open", title: "Take a screenshot or recording", symbol: "camera.viewfinder", words: "screen recording record screen video") {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
        },
    ]

    static let zoom = [
        Action(name: "zoom.in", title: "Zoom in", symbol: "plus.magnifyingglass", words: "magnify enlarge screen larger bigger") { Bridges.current.bar(.zoomIn) },
        Action(name: "zoom.out", title: "Zoom out", symbol: "minus.magnifyingglass", words: "screen smaller") { Bridges.current.bar(.zoomOut) },
        Action(name: "zoom.reset", title: "Zoom back to normal", symbol: "1.magnifyingglass", words: "reset zoom off actual size screen") {
            Bridges.current.bar(.zoomReset)
        },
        Action(name: "zoom.toggle", title: "Zoom on or off", symbol: "magnifyingglass", words: "magnifier magnify screen") { Bridges.current.bar(.zoomToggle) },
    ]

    static let recording = [
        record(.recordToggle, "record.toggle", "Record the screen, or stop", "record.circle", "screen recording video", launcher: false),
        record(.recordScreen, "record.screen", "Record the whole screen", "record.circle", "screen recording video", launcher: false),
        record(.recordRegion, "record.region", "Record a part of the screen", "rectangle.dashed.badge.record", "screen recording video region area"),
        record(.recordWindow, "record.window", "Record a window", "macwindow.badge.plus", "screen recording video"),
        record(.recordStop, "record.stop", "Stop recording", "stop.circle", "screen recording video finish"),
        record(.recordOpen, "record.open", "Open the last recording", listed: false, launcher: false),
        record(.recordShow, "record.show", "Show the last recording in its folder", listed: false, launcher: false),
        record(.recordCopy, "record.copy", "Copy the last recording", listed: false, launcher: false),
        record(.recordShrink, "record.shrink", "Make the last recording smaller", listed: false, launcher: false),
        record(.shotScreen, "shot.screen", "Take a screenshot of the whole screen", "camera.viewfinder", "screen capture picture full screen grab"),
        record(.shotRegion, "shot.region", "Take a screenshot of a part of the screen", "rectangle.dashed", "screen capture picture region area snip grab"),
        record(.shotWindow, "shot.window", "Take a screenshot of a window", "macwindow", "screen capture picture grab"),
        record(.shotOpen, "shot.open", "Open the last screenshot", listed: false, launcher: false),
        record(.shotShow, "shot.show", "Show the last screenshot in its folder", listed: false, launcher: false),
        record(.shotCopy, "shot.copy", "Copy the last screenshot", listed: false, launcher: false),
    ]

    static let notes = [
        Action(name: "notifications.quiet", title: "Do not disturb on or off", symbol: "bell.slash", words: "dnd focus mode silence mute notifications") {
            Bridges.current.note(.quiet(!NoteSource.shared.quiet), nil)
        },
        Action(name: "notifications.clear", title: "Clear all notifications", symbol: "bell.badge", words: "clear notifications dismiss") {
            Bridges.current.note(.clear, nil)
        },
    ]

    static let session = [
        Action(name: "session.lock", title: "Lock the screen", symbol: "lock", words: "lock screen") { Session.lock() },
        Action(name: "session.sleep", title: "Put the Mac to sleep", personal: true) { Session.sleep() },
        Action(name: "session.logout", title: "Log out", personal: true) { Session.ask(.logOut) },
        Action(name: "session.restart", title: "Restart", personal: true) { Session.ask(.restart) },
        Action(name: "session.shutdown", title: "Shut down", personal: true) { Session.ask(.shutDown) },
    ]

    static let system = [
        Action(name: "launcher.open", title: "Open the launcher", launcher: false) { if let keys = LauncherApp.hotkey { Keys.press(keys) } },
        Action(name: "mac.about", title: "About This Mac", symbol: "info.circle", words: "macos version model") {
            openApp("/System/Library/CoreServices/Applications/About This Mac.app")
        },
        Action(name: "mac.settings", title: "Open System Settings", launcher: false) { openApp("/System/Applications/System Settings.app") },
        Action(name: "shelf.clear", title: "Empty the file shelf", symbol: "tray.and.arrow.up", words: "clear shelf notch held files") {
            Bridges.current.held(.clear)
        },
        Action(name: "shelf.paste", title: "Put copied files on the shelf", symbol: "tray.and.arrow.down", words: "clipboard paste notch held") {
            Bridges.current.held(.paste)
        },
        Action(name: "apple_menu.toggle", title: "Keep Apple’s menu bar away, or not", words: "hide menu bar show menu bar") {
            Bridges.current.bar(.appleMenu)
        },
        Action(name: "wm_room.toggle", title: "Keep windows clear of the bar, or not", symbol: "rectangle.split.3x1", words: "gap overlap galene") {
            Bridges.current.bar(.wmRoom)
        },
        Action(name: "desktop.back", title: "Undo the last desktop switch", symbol: "arrow.uturn.backward", words: "previous saved desktop back profile") {
            Bridges.current.bar(.desktopBack)
        },
        Action(name: "bar.next", title: "Next saved bar", symbol: "arrow.triangle.2.circlepath", words: "switch bar change bar") { Bridges.current.bar(.next) },
        Action(name: "bar.toggle", title: "Hide or show the bar") { Bridges.current.bar(.toggle) },
        Action(name: "bar.reload", title: "Reload the bar", symbol: "arrow.clockwise", words: "refresh restart bar", listed: false) {
            Bridges.current.bar(.reload)
        },
        Action(name: "bar.config", title: "Edit the settings file", symbol: "doc.text", words: "kalon toml config file", listed: false) {
            Bridges.current.bar(.config)
        },
        Action(name: "bar.quit", title: "Quit Kalon", listed: false, personal: true) { Bridges.current.bar(.quit) },
    ]

    /// Those that need a word more. The launcher asks for it.
    /// Of two that fit equally well, the launcher puts the one with fewer letters first, name and words together.
    static let typed = [
        TypedAction(name: "volume.set", title: "Volume", symbol: "speaker.wave.2", words: "set volume", hint: share, panel: "volume") { words in
            level(words).map { new in { SoundSource.output.fresh { $0.set(new($0.level ?? 0)) } } }
        },
        TypedAction(name: "microphone.set", title: "Microphone level", symbol: "mic", words: "mic level input volume", hint: share, panel: "microphone") {
            words in
            level(words).map { new in { SoundSource.input.fresh { $0.set(new($0.level ?? 0)) } } }
        },
        TypedAction(name: "brightness.set", title: "Brightness", symbol: "sun.max", words: "set brightness", hint: share, panel: "brightness") { words in
            level(words).map { new in { BrightnessSource.shared.fresh { $0.set(new($0.level ?? 0)) } } }
        },
        TypedAction(
            name: "night_light.warmth", title: "Night Shift warmth", symbol: "thermometer.medium", words: "warmer cooler colour color temperature", hint: share,
            panel: "control.screen"
        ) {
            words in
            level(words).map { new in { ScreenSource.shared.fresh { $0.warm(new($0.warmth)) } } }
        },
        TypedAction(
            name: "sound.output", title: "Choose the sound output", symbol: "hifispeaker", words: "speakers headphones airpods audio output",
            hint: "a few letters of its name", panel: "volume"
        ) { choose($0, .output, "volume") },
        TypedAction(
            name: "sound.input", title: "Choose the microphone", symbol: "mic", words: "mic audio input", hint: "a few letters of its name", panel: "microphone"
        ) { choose($0, .input, "microphone") },
        TypedAction(name: "workspace", title: "Go to workspace", symbol: "square.grid.3x1.below.line.grid.1x2", words: "desktop space", hint: "its number") {
            words in
            Int(words).map { number in { WorkspaceSource.go(.number(number)) } }
        },
        TypedAction(name: "bar.use", title: "Use a saved bar", symbol: "rectangle.stack", words: "switch bar", hint: "a few letters of its name", panel: "bar")
        { words in
            BarChange("use." + words).map { change in { Bridges.current.change(change) } }
        },
        TypedAction(
            name: "desktop.use", title: "Use a saved desktop", symbol: "macwindow.on.rectangle", words: "switch desktop profile theme look wallpaper launcher",
            hint: "a few letters of its name", panel: "bar"
        ) { words in
            BarChange("desktop." + words).map { change in { Bridges.current.change(change) } }
        },
        TypedAction(name: "bar.save", title: "Save this bar", symbol: "square.and.arrow.down", words: "keep bar", hint: "a name for it", panel: "bar") {
            words in
            BarChange("save." + words).map { change in { Bridges.current.change(change) } }
        },
    ]
    private static let share = "0 to 100, or +10"

    /// "40", "40%" or "+10": what a level becomes. nil when it is none of these.
    static func level(_ words: String) -> ((Float) -> Float)? {
        let bare = words.filter { $0 != " " && $0 != "%" }
        guard words.range(of: #"^ *[+-]?\d+(\.\d+)? *%? *$"#, options: .regularExpression) != nil, let number = Float(bare), abs(number) <= 100 else {
            return nil
        }
        let steps = bare.hasPrefix("+") || bare.hasPrefix("-")
        return { now in min(1, max(0, (steps ? now : 0) + number / 100)) }
    }
    /// The one name that these letters fit: as a whole, then as its beginning, then with every word somewhere in it.
    static func near(_ words: String, in names: [String]) -> String? {
        func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let asked = plain(words)
        guard !asked.isEmpty else { return nil }
        let ways: [(String) -> Bool] = [
            { $0 == asked }, { $0.hasPrefix(asked) }, { name in asked.split(separator: " ").allSatisfy { name.contains($0) } },
        ]
        let fits = ways.lazy.map { way in names.filter { way(plain($0)) } }.first { !$0.isEmpty }
        return fits?.count == 1 ? fits?[0] : nil
    }
    /// Which devices there are is only known at that moment, so the panel may still have to help out.
    private static func choose(_ words: String, _ sound: SoundSource, _ panel: String) -> (() -> Void)? {
        guard !words.isEmpty else { return nil }
        return {
            sound.fresh { sound in
                if let name = near(words, in: sound.devices.map(\.name)), let device = sound.devices.first(where: { $0.name == name }) {
                    sound.use(device.id)
                } else {
                    Bridges.current.openPanel(panel, from: nil, widget: nil)
                }
            }
        }
    }

    private static func panel(_ name: String, _ title: String, _ symbol: String = "menubar.rectangle", _ words: String = "", launcher: Bool = true) -> Action {
        Action(name: "panel." + name, title: title, symbol: symbol, words: words, launcher: launcher) {
            Bridges.current.openPanel(name, from: nil, widget: nil)
        }
    }
    private static func record(
        _ order: BarOrder, _ name: String, _ title: String, _ symbol: String = "record.circle", _ words: String = "", listed: Bool = true,
        launcher: Bool = true
    ) -> Action {
        Action(name: name, title: title, symbol: symbol, words: words, listed: listed, launcher: launcher) { Bridges.current.bar(order) }
    }
    /// The launcher finds the pages of System Settings by itself.
    private static func page(_ name: String, _ title: String, _ id: String) -> Action {
        Action(name: name, title: title, listed: false, launcher: false) { SystemSettings.open(id) }
    }

    /// What the settings app offers for a click.
    static let choices: [(name: String, title: String)] = {
        var list: [(name: String, title: String)] = [("none", "Nothing")]
        list += panels.map { ($0.name, $0.title) }
        list += all.filter(\.listed).map { ($0.name, $0.title) }
        return list + [("settings.open", "Open Kalon Settings")]
    }()
    /// The choice behind a name in the settings file.
    static func choice(_ name: String) -> (name: String, title: String)? { choices.first { $0.name == current(name) } }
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
