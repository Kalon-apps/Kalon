import SwiftUI

/// The bar's own menu, behind a right click on an empty part of it.
enum BarMenuPanel: PanelKind {
    static let name = "bar", width: CGFloat? = 300
    static func view(_: PanelRequest) -> some View { Details(config: Skin.config ?? Config(user: [:], dir: Shelf.folder)) }

    struct Details: View {
        private enum Part { case look, icons }
        let config: Config, looks: [String]
        @State private var open: Part?
        @State private var icons: [SeenIcon]
        @State private var hidden: [String]
        @State private var away: Bool
        @State private var room: Bool

        init(config: Config) {
            self.config = config
            looks = Shelf.names("looks", "toml", in: [config.dir, Shelf.folder])
            let hidden = (config.root.get(["widget", "tray", "hide"]) as? [Any] ?? []).compactMap { $0 as? String }
            _hidden = State(initialValue: hidden)
            _icons = State(initialValue: SeenIcon.all(hidden: hidden))
            _away = State(initialValue: config.flag("bar", "hide_apple_menu"))
            _room = State(initialValue: config.flag("bar", "omniwm_room"))
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                entry("About This Mac", "mac.about")
                entry("System Settings…", "mac.settings")
                Line()
                position
                fold("Look", .look, config.str("bar", "look").capitalized)
                if open == .look { choices }
                if !icons.isEmpty {
                    fold("Menu bar icons", .icons, "\(icons.filter { !$0.isHidden(by: hidden) }.count) of \(icons.count)")
                    if open == .icons { pictures }
                }
                Line()
                if AppleMenuBar.canFade { toggle("Keep Apple’s menu bar away", $away, "apple_menu.toggle") }
                if OmniWMRoom.possible { toggle("Keep OmniWM clear of the bar", $room, "omniwm_room.toggle") }
                Line()
                entry("Settings…", "settings.open")
                entry("Edit the settings file", "bar.config")
                entry("Reload", "bar.reload")
                entry("Quit dbar", "bar.quit")
            }
            .scrollsWhenTall().padding(-6)
        }

        private func entry(_ title: String, _ action: String) -> some View {
            Row {
                (NSApp.delegate as? PanelApp)?.close()
                Actions.perform(action)
            } label: {
                Text(title)
            }
        }
        private func toggle(_ title: String, _ on: Binding<Bool>, _ action: String) -> some View {
            HStack {
                Text(title).lineLimit(1)
                Spacer(minLength: 6)
                Switch(on: on.wrappedValue, label: title) {
                    on.wrappedValue.toggle()
                    Actions.perform(action)
                }
            }.padding(.horizontal, 10).padding(.vertical, 5)
        }
        /// Four small screens, each with the bar where it would be.
        private var position: some View {
            HStack(spacing: 4) {
                Text("Position")
                Spacer(minLength: 6)
                ForEach([("top", "topthird"), ("bottom", "bottomthird"), ("left", "leftthird"), ("right", "rightthird")], id: \.0) { edge, part in
                    let on = config.str("bar", "position") == edge
                    Button {
                        Actions.perform("bar.position.\(edge)")
                    } label: {
                        Symbol(name: "rectangle.\(part).inset.filled", size: 14).foregroundStyle(ink(on ? "on_primary" : "on_surface_variant"))
                            .frame(width: 32, height: 24).background(ink(on ? "primary" : "on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }.buttonStyle(Pressed()).accessibilityLabel(edge.capitalized).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.horizontal, 10).padding(.vertical, 4)
        }
        private func fold(_ title: String, _ part: Part, _ fact: String) -> some View {
            Row {
                open = open == part ? nil : part
            } label: {
                HStack {
                    Text(title)
                    Spacer()
                    Text(fact).foregroundStyle(ink("on_surface_variant"))
                    Symbol(name: open == part ? "chevron.down" : "chevron.right", size: 10)
                }
            }
        }
        private var choices: some View {
            ForEach(looks, id: \.self) { look in
                Row {
                    Actions.perform("bar.look.\(look)")
                } label: {
                    HStack {
                        Text(look.capitalized)
                        Spacer()
                        if look == config.str("bar", "look") { Symbol(name: "checkmark", size: 11) }
                    }
                }.padding(.leading, 14)
            }
        }
        private var pictures: some View {
            ForEach(icons) { icon in
                let shown = !icon.isHidden(by: hidden)
                HStack(spacing: 8) {
                    Image(nsImage: icon.picture(config, size: 15, color: Skin.theme.color("on_surface"))).frame(width: 24)
                    Text(icon.hint.isEmpty || icon.hint == "Not running" ? icon.name : icon.hint).lineLimit(1)
                    Spacer(minLength: 6)
                    Switch(on: shown, label: icon.name) { show(icon, !shown) }
                }.padding(.horizontal, 10).padding(.vertical, 4).padding(.leading, 14)
            }
        }
        private func show(_ icon: SeenIcon, _ on: Bool) {
            let names = icon.names(toShow: on, hidden)
            hidden = on ? hidden.filter { !names.contains($0) } : hidden + names
            for name in names { Bridges.current.icon(name, shown: on) }
        }
    }
    private struct Line: View {
        var body: some View { Rectangle().fill(ink("outline_variant")).frame(height: 1).padding(.vertical, 5).padding(.horizontal, 10) }
    }
}
