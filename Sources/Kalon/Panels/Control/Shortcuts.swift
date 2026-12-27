import SwiftUI

/// A button on the first page of the control center. To add one: a line here, and its name in the list of `shortcuts` in Resources/settings.toml.
struct Shortcut: Identifiable {
    let id: String, title: String, action: String
    /// Opened with a right click.
    var page: String?
    var needs: [Source] = []
    /// What a switch says when it is on and when it is off. nil for a button that only does something.
    var words: (on: String, off: String)?
    let state: () -> (icon: String, detail: String, on: Bool)
    /// Of its icon, and of all of it while it is on.
    var color: () -> String? = { nil }
    /// In place of the action.
    var press: ((ControlPage.Go) -> Void)?

    /// Not on offer where an extension with this permission does the same and more. Who has it already keeps it.
    var lessThan: String?

    static func find(_ name: String) -> Shortcut? { all.first { $0.id == name } }
    /// The names of all that can be there, with the settings in this folder.
    static func offered(_ folder: URL) -> [String] {
        let extensions = Extension.list(folder.appendingPathComponent("extensions")).filter { find($0.id) == nil }
        return all.filter { own in !extensions.contains { $0.permissions.contains(own.lessThan ?? "") } }.map(\.id) + extensions.map(\.id)
    }
    /// One of Kalon's own, or an extension's.
    static func find(_ name: String, in folder: URL) -> Shortcut? { find(name) ?? Extension.installed(name, folder).map(Shortcut.init) }
    static let all = [
        Shortcut(id: "wifi", title: "Wi-Fi", action: "wifi.toggle", page: "wifi", needs: [WifiSource.shared], words: ("On", "Off")) {
            let now = WifiSource.shared.wifi
            return (now.on ? "wifi" : "wifi.slash", !now.on ? "Off" : now.name ?? (now.connected ? "Connected" : "Not connected"), now.on)
        },
        Shortcut(id: "bluetooth", title: "Bluetooth", action: "bluetooth.toggle", page: "bluetooth", needs: [BluetoothSource.shared], words: ("On", "Off")) {
            let now = BluetoothSource.shared
            return ("bluetooth", now.on ? now.devices.first(where: \.connected)?.name ?? "On" : "Off", now.on)
        },
        mode("dark_mode", page: "screen"), mode("night_light", page: "screen"), mode("awake", page: "battery"), mode("lid", page: "battery"),
        Shortcut(id: "microphone", title: "Microphone", action: "microphone.mute", page: "sound", needs: [SoundSource.input], words: ("Muted", "Ready")) {
            SoundSource.input.muted ? ("mic.slash.fill", "Muted", true) : ("mic.fill", "Ready", false)
        },
        Shortcut(id: "sound", title: "Sound", action: "volume.mute", page: "sound", needs: [SoundSource.output], words: ("Muted", "On")) {
            SoundSource.output.muted ? ("speaker.slash.fill", "Muted", true) : ("speaker.wave.2.fill", "On", false)
        },
        Shortcut(id: "music", title: "Music", action: "music.toggle", page: "music", needs: [MusicSource.shared], words: ("Playing", "Paused")) {
            let on = MusicSource.shared.song?.playing == true
            return (on ? "pause.fill" : "play.fill", on ? "Playing" : "Paused", on)
        },
        mode("quiet", page: "notifications", off: "bell.fill"),
        button("screenshot", "Screenshot", "Picture or video", "camera.viewfinder", "screenshot.open", lessThan: "recording"),
        button("lock", "Lock", "Lock the screen", "lock.fill", "session.lock"),
        button("session", "Session", "Sleep, restart…", "power", "panel.session"),
        button("launcher", "Launcher", "Search anything", "magnifyingglass", "launcher.open"),
        button("settings", "Settings", "Change the bar", "gearshape.fill", "settings.open"),
    ]

    private static func mode(_ id: String, page: String, off: String? = nil) -> Shortcut {
        let mode = Mode.find(id)!
        return Shortcut(id: id, title: mode.title, action: mode.action, page: page, needs: [mode.source], words: ("On", "Off")) {
            let on = mode.on()
            return (on ? mode.icon : off ?? mode.icon, on ? "On" : "Off", on)
        }
    }
    private static func button(_ id: String, _ title: String, _ detail: String, _ icon: String, _ action: String, lessThan: String? = nil) -> Shortcut {
        var new = Shortcut(id: id, title: title, action: action) { (icon, detail, false) }
        new.lessThan = lessThan
        return new
    }
}

struct Shortcuts: View {
    let list: [Shortcut], labels: Bool, go: ControlPage.Go
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Measure.gap), count: labels ? 3 : 6), spacing: Measure.gap) {
            ForEach(list) { item in Live(item.needs) { ShortcutButton(item: item, labels: labels, go: go) } }
        }
    }
}
private struct ShortcutButton: View {
    let item: Shortcut, labels: Bool, go: ControlPage.Go
    @State private var over = false
    @State private var overMore = false
    var body: some View {
        let now = item.state()
        if let words = item.words {
            Prompt(on: now.on) {
                Actions.perform(item.action)
            } content: { on, press in
                tile((now.icon, on == now.on ? now.detail : on ? words.on : words.off, on), press)
            }
        } else {
            tile(now) { if let press = item.press { press(go) } else { Actions.perform(item.action) } }
        }
    }
    private func tile(_ now: (icon: String, detail: String, on: Bool), _ press: @escaping () -> Void) -> some View {
        Button {
            press()
        } label: {
            HStack(spacing: 9) {
                FeedPanel.Picture(name: now.icon, widget: item.id, size: 16).frame(width: labels ? 22 : nil)
                    .foregroundStyle(ink(now.on ? front : item.color() ?? "on_surface"))
                if labels {
                    VStack(alignment: .leading, spacing: 1) {
                        // An extension may have a longer name than any of Kalon's own.
                        Text(item.title).fontWeight(.semibold).lineLimit(item.press == nil ? 1 : 2).minimumScaleFactor(0.85)
                        if !now.detail.isEmpty { Text(now.detail).font(face(11)).monospacedDigit().opacity(0.88).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
            }.padding(.horizontal, labels ? 11 : 0).frame(maxWidth: .infinity).frame(height: 58).contentShape(Rectangle())
                .foregroundStyle(ink(now.on ? front : "on_surface"))
                .background(
                    ink(now.on ? item.color() ?? "primary" : over ? "on_surface/0.12" : "on_surface/0.07"), in: RoundedRectangle(cornerRadius: Measure.card))
        }.buttonStyle(Pressed()).onHover { over = $0 }.animation(Animation(.fade), value: over).animation(Animation(.fade), value: now.on)
            .overlay { if let page = item.page { RightClick { go(page) } } }
            .overlay(alignment: .topTrailing) { if labels, let page = item.page { more(page, now.on) } }
            .help(labels ? "" : now.detail.isEmpty ? item.title : "\(item.title): \(now.detail)").accessibilityLabel(item.title).accessibilityValue(now.detail).accessibilityAddTraits(
                now.on ? .isSelected : [])
    }
    /// What is on it while it is on. A colour of an extension's choice is as strong as the main one, or as "error".
    private var front: String { item.color() == nil ? "on_primary" : "surface" }
    /// The way to the tile's own page, for those who do not know about the right click.
    private func more(_ page: String, _ on: Bool) -> some View {
        Button {
            go(page)
        } label: {
            Symbol(name: "chevron.right", size: 9).frame(width: 22, height: 22).background(
                ink(overMore ? (on ? front + "/0.2" : "on_surface/0.12") : "none"), in: Circle()
            )
            .foregroundStyle(ink(on ? front : "on_surface")).opacity(overMore ? 1 : over ? 0.8 : 0.45).contentShape(Circle())
        }.buttonStyle(Pressed(depth: 0.85)).padding(4).onHover { overMore = $0 }.help("More about \(item.title)").accessibilityLabel("More about \(item.title)")
    }
}

/// Hears right clicks and lets every other click through.
private struct RightClick: NSViewRepresentable {
    let action: () -> Void
    func makeNSView(context: Context) -> Pad { Pad() }
    func updateNSView(_ pad: Pad, context: Context) { pad.action = action }
    final class Pad: NSView {
        var action: () -> Void = {}
        override func hitTest(_ point: NSPoint) -> NSView? { NSApp.currentEvent?.type == .rightMouseDown ? super.hitTest(point) : nil }
        override func rightMouseDown(with event: NSEvent) { action() }
    }
}
