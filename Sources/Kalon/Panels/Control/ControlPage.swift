import SwiftUI

/// One page of the control center. To add one: a line here, and its name in the list of `pages` in Resources/settings.toml.
struct ControlPage: Identifiable {
    typealias Go = (String) -> Void
    let id: String, title: String, icon: String
    /// The page of System Settings about the same thing.
    var settings: String?
    /// Where Kalon Settings has the options of an extension.
    var options: String?
    var needs: [Source] = []
    /// Some only make sense on some Macs.
    var exists: () -> Bool = { true }
    fileprivate let content: (ControlPanel.Choice, @escaping Go) -> AnyView
    func view(_ choice: ControlPanel.Choice, _ go: @escaping Go) -> some View { Live(needs) { content(choice, go) } }

    static func find(_ name: String) -> ControlPage? { all.first { $0.id == name } }
    /// One of Kalon's own, or that of an extension with a button.
    static func find(_ name: String, in config: Config) -> ControlPage? {
        find(name) ?? config.inControl.first { ControlExtension.page($0.id) == name }.map(ControlPage.init)
    }
    private init(_ ext: Extension) {
        self.init(id: ControlExtension.page(ext.id), title: ext.name, icon: ext.icon, options: "settings.extensions.bar.\(ext.id)") { _, _ in
            AnyView(ExtensionPage(id: ext.id, rows: ControlExtension.of(ext.id).rows))
        }
    }
    private init(
        id: String, title: String, icon: String, settings: String? = nil, options: String? = nil, needs: [Source] = [], exists: @escaping () -> Bool = { true },
        content: @escaping (ControlPanel.Choice, @escaping Go) -> AnyView
    ) {
        (self.id, self.title, self.icon, self.settings, self.options, self.needs, self.exists, self.content) = (id, title, icon, settings, options, needs, exists, content)
    }
    static let home = page("home", "Home", "house.fill") { HomePage(choice: $0, go: $1) }
    static let all = [
        home,
        page("sound", "Sound", "speaker.wave.2.fill", settings: "volume.settings", needs: [SoundSource.output, SoundSource.input, AppVolumeSource.shared]) {
            _, _ in SoundPage()
        },
        page(
            "screen", "Screen", "sun.max.fill", settings: "screen.settings",
            needs: [BrightnessSource.shared, ScreenSource.shared, AwakeSource.shared, LidSource.shared]
        ) { _, _ in ScreenPage() },
        page("wifi", "Wi-Fi", "wifi", settings: "wifi.settings", needs: [WifiSource.shared]) { _, _ in WifiPage() },
        page("bluetooth", "Bluetooth", "bluetooth", settings: "bluetooth.settings", needs: [BluetoothSource.shared]) { _, _ in
            PanelCard { BluetoothPanel.Details(link: false) }
        },
        page("music", "Music", "music.note", needs: [MusicSource.shared]) { _, _ in PanelCard { MusicPanel.Details(large: true) } },
        page("notifications", "Notifications", "bell.fill") { _, _ in NotificationsPage() },
        page("calendar", "Calendar", "calendar") { _, _ in PanelCard { CalendarPanel.Month(wide: true) } },
        page("weather", "Weather", "cloud.sun.fill", needs: [WeatherSource.shared]) { _, _ in WeatherPage() },
        page("system", "System", "cpu", needs: [SystemSource.shared]) { _, _ in SystemPage() },
        page(
            "battery", "Battery", "battery.75percent", settings: "battery.settings",
            needs: [BatterySource.shared, BluetoothSource.shared, AwakeSource.shared, LidSource.shared],
            exists: { BatterySource.present }
        ) { _, _ in BatteryPage() },
    ]

    private static func page(
        _ id: String, _ title: String, _ icon: String, settings: String? = nil, needs: [Source] = [], exists: @escaping () -> Bool = { true },
        @ViewBuilder _ view: @escaping (ControlPanel.Choice, @escaping Go) -> some View
    ) -> ControlPage {
        ControlPage(id: id, title: title, icon: icon, settings: settings, needs: needs, exists: exists) { AnyView(view($0, $1)) }
    }
}

/// The same rows as in the panel it has at the bar.
struct ExtensionPage: View {
    let id: String
    @ObservedObject var rows: FeedModel
    var body: some View {
        PanelCard {
            if rows.rows.isEmpty {
                Text("Nothing to show yet").foregroundStyle(ink("on_surface_variant"))
            } else {
                FeedPanel.Details(widget: id, model: rows)
            }
        }
    }
}

struct SoundPage: View {
    @ObservedObject var output = SoundSource.output
    @ObservedObject var input = SoundSource.input
    @ObservedObject var apps = AppVolumeSource.shared
    @State private var permission = SoundPermission.state
    var body: some View {
        Caption("Output")
        end(output, icon: "speaker.wave.2.fill", off: "speaker.slash.fill", device: "hifispeaker", name: "Volume")
        Caption("Microphone")
        end(input, icon: "mic.fill", off: "mic.slash.fill", device: "mic", name: "Microphone level")
        Caption("Apps")
        PanelCard {
            if apps.apps.isEmpty {
                Text("Apps show up here while they play something.").foregroundStyle(ink("on_surface_variant"))
            } else if permission != .granted {
                ask
            } else {
                VStack(spacing: 10) { ForEach(apps.apps) { row($0) } }
            }
        }
    }
    private func end(_ sound: SoundSource, icon: String, off: String, device: String, name: String) -> some View {
        PanelCard {
            VStack(spacing: 8) {
                if let level = sound.level {
                    Pill(icon: sound.muted ? off : icon, value: Double(level), label: name, quiet: sound.muted, press: sound.toggleMute) {
                        sound.set(Float($0))
                    }
                } else {
                    Text("Its volume is set on the device itself.").foregroundStyle(ink("on_surface_variant"))
                }
                DeviceList(sound: sound, icon: device).padding(.horizontal, 6)
            }
        }
    }
    private func row(_ app: SoundApp) -> some View {
        HStack(spacing: 11) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(app.name).fontWeight(.medium).lineLimit(1)
                    Spacer()
                    Text("\(Int((app.level * 100).rounded()))%").font(face(11)).monospacedDigit().foregroundStyle(ink("on_surface_variant"))
                }
                Slide(value: Double(app.level), height: 7, label: "Volume of \(app.name)") { apps.set(app.id, Float($0)) }
            }
        }
    }
    private var ask: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: -6) {
                ForEach(apps.apps.prefix(6)) { Image(nsImage: NSWorkspace.shared.icon(forFile: $0.id)).resizable().frame(width: 26, height: 26) }
            }
            Text("Give each app its own volume").fontWeight(.semibold)
            Text(
                permission == .denied
                    ? "macOS blocks this now. Allow Kalon under Screen & System Audio Recording."
                    : "macOS counts this as recording an app's sound, so it asks you once. Kalon keeps and sends nothing."
            )
            .font(face(11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
            LinkRow(permission == .denied ? "Open System Settings…" : "Allow…", icon: "hand.raised.fill") {
                if permission == .denied { Actions.perform("app_volume.access") } else { SoundPermission.ask { _ in permission = SoundPermission.state } }
            }
        }
    }
}

struct ScreenPage: View {
    @ObservedObject var brightness = BrightnessSource.shared
    @ObservedObject var screen = ScreenSource.shared
    var body: some View {
        if let level = brightness.level {
            PanelCard { Pill(icon: "sun.max.fill", value: Double(level), label: "Brightness") { brightness.set(Float($0)) } }
        }
        PanelCard {
            VStack(spacing: 14) {
                SwitchRow(icon: "circle.lefthalf.filled", title: "Dark mode", on: screen.dark) { Actions.perform("dark_mode.toggle") }
                if let warm = screen.warm {
                    SwitchRow(icon: "moon.fill", title: "Night Shift", detail: "Warmer colours, easier on the eyes at night", on: warm) {
                        Actions.perform("night_light.toggle")
                    }
                }
                if screen.warm == true {
                    HStack(spacing: 11) {
                        Symbol(name: "thermometer.medium", size: 13).frame(width: 22)
                        Slide(value: Double(screen.warmth), live: false, label: "Warmth") { screen.set(warmth: Float($0)) }
                    }
                }
                if let trueTone = screen.trueTone {
                    SwitchRow(icon: "sun.haze.fill", title: "True Tone", detail: "Matches the light in the room", on: trueTone) {
                        Actions.perform("true_tone.toggle")
                    }
                }
            }
        }
        AwakeCard()
    }
}

/// Both ways to keep the Mac from sleeping. On the screen page and on the battery page.
struct AwakeCard: View {
    @ObservedObject var awake = AwakeSource.shared
    @ObservedObject var lid = LidSource.shared
    var body: some View {
        PanelCard {
            VStack(spacing: 14) {
                SwitchRow(icon: "cup.and.saucer.fill", title: "Keep the screen on", detail: "Until you turn this off", on: awake.on) {
                    Actions.perform("awake.toggle")
                }
                SwitchRow(
                    icon: "laptopcomputer", title: "Keep running with the lid closed",
                    detail: "It can get warm. Stops at \(LidSource.reserve)% battery", on: lid.on
                ) { Actions.perform("lid.toggle") }
            }
        }
    }
}

struct WeatherPage: View {
    @ObservedObject var source = WeatherSource.shared
    var body: some View {
        if let now = source.weather {
            today(now)
            hours(now)
            days(now)
        } else {
            PanelCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text(source.trouble ?? (source.town.isEmpty ? "Which town?" : "Asking for the weather…")).fontWeight(.semibold)
                    if source.town.isEmpty { Text("Nothing is looked up until you set one.").foregroundStyle(ink("on_surface_variant")) }
                    if source.town.isEmpty || source.trouble != nil { LinkRow("Set your town…", icon: "mappin.and.ellipse", "settings.control") }
                }
            }
        }
    }
    private func degrees(_ number: Double) -> String { "\(Int(number.rounded()))°" }
    private func today(_ now: Weather) -> some View {
        let look = Weather.look(now.code, day: now.isDay)
        return PanelCard {
            HStack(spacing: 14) {
                Image(systemName: look.icon).symbolRenderingMode(.hierarchical).font(.system(size: 38)).foregroundStyle(ink("primary")).frame(width: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(degrees(now.degrees)).font(face(28, .bold))
                    Text(look.words + " in " + now.place).lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Feels like \(degrees(now.feels))")
                    Text("Wind \(Int(now.wind.rounded())) \(source.fahrenheit ? "mph" : "km/h")")
                    Text("Humidity \(now.humidity)%")
                }.font(face(11)).foregroundStyle(ink("on_surface_variant"))
            }
        }
    }
    private func hours(_ now: Weather) -> some View {
        PanelCard {
            HStack(spacing: 0) {
                ForEach(now.hours.enumerated().filter { $0.offset % 2 == 0 }.map(\.element), id: \.date) { hour in
                    VStack(spacing: 7) {
                        Text(now.says(hour.date, .dateTime.hour())).font(face(11)).foregroundStyle(ink("on_surface_variant"))
                        Symbol(name: Weather.look(hour.code, day: hour.isDay).icon, size: 15).frame(height: 18)
                        Text(degrees(hour.degrees)).fontWeight(.medium)
                    }.frame(maxWidth: .infinity)
                }
            }
        }
    }
    private func days(_ now: Weather) -> some View {
        let low = now.days.map(\.low).min() ?? 0
        let span = max(1, (now.days.map(\.high).max() ?? 1) - low)
        return PanelCard {
            VStack(spacing: 11) {
                ForEach(now.days, id: \.date) { day in
                    HStack(spacing: 10) {
                        Text(day.date == now.days.first?.date ? "Today" : now.says(day.date, .dateTime.weekday(.wide))).lineLimit(1).frame(
                            width: 96, alignment: .leading)
                        Symbol(name: Weather.look(day.code).icon).frame(width: 24)
                        Text(day.rain > 15 ? "\(day.rain)%" : "").font(face(11)).foregroundStyle(ink("primary")).frame(width: 36, alignment: .leading)
                        Text(degrees(day.low)).foregroundStyle(ink("on_surface_variant")).frame(width: 34, alignment: .trailing)
                        GeometryReader { box in
                            Capsule().fill(ink("on_surface/0.1"))
                            Capsule().fill(ink("primary")).frame(width: max(6, box.size.width * (day.high - day.low) / span)).offset(
                                x: box.size.width * (day.low - low) / span)
                        }.frame(height: 5)
                        Text(degrees(day.high)).frame(width: 34, alignment: .trailing)
                    }.monospacedDigit()
                }
            }
        }
    }
}

struct SystemPage: View {
    @ObservedObject var source = SystemSource.shared
    var body: some View {
        let now = source.load
        HStack(spacing: Measure.gap) {
            meter("Processor", now.processor, SystemSource.model, \.processor)
            meter("Memory", now.memory, "\(size(now.memoryUsed)) of \(size(SystemSource.memory))", \.memory)
        }
        HStack(spacing: Measure.gap) {
            if let graphics = now.graphics { meter("Graphics", graphics, "Built in") { $0.graphics ?? 0 } }
            meter("Disk", now.disk, "\(size(UInt64(max(0, now.diskFree)), .file)) free", nil)
        }
        PanelCard {
            VStack(spacing: 9) {
                Fact("Download", size(UInt64(now.down), .file) + "/s")
                Fact("Upload", size(UInt64(now.up), .file) + "/s")
                if now.swap > 0 { Fact("Memory moved to disk", size(now.swap)) }
                Fact("macOS", ProcessInfo.processInfo.operatingSystemVersionString.replacingOccurrences(of: "Version ", with: ""))
                Fact("Running for", SystemSource.started.spokenUptime)
                LinkRow("Open Activity Monitor…") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) }
            }
        }
    }
    private func size(_ bytes: UInt64, _ style: ByteCountFormatter.CountStyle = .memory) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: style)
    }
    private func meter(_ title: String, _ value: Double, _ detail: String, _ past: ((LoadTrail.Moment) -> Float)?) -> some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 5) {
                Heading(title, "\(Int((value * 100).rounded()))%")
                if let past {
                    Graph(values: source.history.map { Double(past($0)) }).frame(height: 38)
                } else {
                    Slide(value: value, height: 7) { _ in }.allowsHitTesting(false).frame(height: 38)
                }
                Text(detail).font(face(11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
            }
        }
    }
}
extension Date {
    /// "3 days, 4 hours"
    var spokenUptime: String {
        let words = DateComponentsFormatter()
        words.unitsStyle = .full
        words.maximumUnitCount = 2
        words.allowedUnits = [.day, .hour, .minute]
        return words.string(from: self, to: Date()) ?? ""
    }
}

struct BatteryPage: View {
    @ObservedObject var bluetooth = BluetoothSource.shared
    var body: some View {
        PanelCard { BatteryPanel.Details(link: false) }
        PanelCard {
            VStack(spacing: 10) {
                if let health = BatterySource.health {
                    Fact("Health", "\(health.percent)%")
                    Fact("Charged", "\(health.cycles) times")
                }
                Fact("Low Power Mode", ProcessInfo.processInfo.isLowPowerModeEnabled ? "On" : "Off")
            }
        }
        let others = bluetooth.devices.filter { $0.connected && $0.battery != nil }
        if !others.isEmpty { PanelCard { VStack(spacing: 10) { ForEach(others) { Fact($0.name, "\($0.battery ?? 0)%") } } } }
        AwakeCard()
    }
}
