import SwiftUI

/// The bar's own menu, behind a right click on an empty part of it.
enum BarMenuPanel: PanelKind {
    static let name = "bar", width: CGFloat? = 300
    static func view(_: PanelRequest) -> some View {
        let config = Skin.config ?? Config(user: [:], dir: Shelf.folder)
        let file = (NSApp.delegate as? PanelApp)?.file ?? SettingsFile(config.dir.appendingPathComponent("kalon.toml"))
        return Details(config: config, saved: SavedBars(file), whole: SavedDesktops(file))
    }

    struct Details: View {
        private enum Part { case desktops, saved, look, icons }
        let config: Config, looks: [String], desktops: [String], desktop: String?
        @State private var bars: [String]
        @State private var bar: String?
        @State private var name = ""
        @FocusState private var naming: Bool
        @State private var open: Part?
        @State private var icons: [SeenIcon]
        @State private var hidden: [String]
        @State private var away: Bool
        @State private var room: Bool

        init(config: Config, saved: SavedBars, whole: SavedDesktops) {
            (desktops, desktop) = (whole.names, whole.current)
            _bars = State(initialValue: saved.names)
            _bar = State(initialValue: saved.current)
            self.config = config
            looks = Shelf.names("looks", "toml", in: [config.dir, Shelf.folder])
            let hidden = (config.root.get(["widget", "tray", "hide"]) as? [Any] ?? []).compactMap { $0 as? String }
            _hidden = State(initialValue: hidden)
            _icons = State(initialValue: SeenIcon.all(hidden: hidden))
            _away = State(initialValue: config.flag("bar", "hide_apple_menu"))
            _room = State(initialValue: config.flag("bar", "wm_room"))
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                entry("About This Mac", "mac.about")
                entry("System Settings…", "mac.settings")
                MenuLine()
                fold("Desktops", .desktops, desktop ?? (desktops.isEmpty ? "None" : "\(desktops.count)"))
                if open == .desktops { whole }
                fold("Saved bars", .saved, bar ?? (bars.isEmpty ? "None" : "\(bars.count)"))
                if open == .saved { kept }
                position
                fold("Look", .look, config.str("bar", "look").capitalized)
                if open == .look { choices }
                if !icons.isEmpty {
                    fold("Menu bar icons", .icons, "\(icons.filter { !$0.isHidden(by: hidden) }.count) of \(icons.count)")
                    if open == .icons { pictures }
                }
                MenuLine()
                if AppleMenuBar.canFade { toggle("Keep Apple’s menu bar away", $away, "apple_menu.toggle") }
                if WindowManager.inUse() != nil { toggle("Keep windows clear of the bar", $room, "wm_room.toggle") }
                MenuLine()
                entry("Settings…", "settings.bar." + config.name)
                entry("Edit the settings file", "bar.config")
                entry("Reload", "bar.reload")
                entry("About Kalon", "settings.about")
                entry("Quit Kalon", "bar.quit")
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
                        Actions.perform("bar." + BarChange.position(edge, of: config.name).words)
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
                    Text(title).layoutPriority(1)
                    Spacer()
                    Text(fact).lineLimit(1).foregroundStyle(ink("on_surface_variant"))
                    Symbol(name: open == part ? "chevron.down" : "chevron.right", size: 10)
                }
            }
        }
        @ViewBuilder private var whole: some View {
            ForEach(desktops, id: \.self) { one in
                Row {
                    (NSApp.delegate as? PanelApp)?.close()
                    Actions.perform("desktop.use.\(one)")
                } label: {
                    HStack {
                        Text(one).lineLimit(1)
                        Spacer()
                        if one == desktop { Symbol(name: "checkmark", size: 11) }
                    }
                }.padding(.leading, 14)
            }
            entry("Save Desktop…", "settings.desktops.save").padding(.leading, 14)
        }
        /// The saved bars, and a field to save this one as well.
        @ViewBuilder private var kept: some View {
            ForEach(bars, id: \.self) { one in
                Row {
                    Actions.perform("bar.use.\(one)")
                } label: {
                    HStack {
                        Text(one).lineLimit(1)
                        Spacer()
                        if one == bar { Symbol(name: "checkmark", size: 11) }
                    }
                }.padding(.leading, 14)
            }
            TextField("Save this bar as…", text: $name).textFieldStyle(.plain).focused($naming).padding(.horizontal, 10).frame(height: 28)
                .background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8)).padding(.leading, 24).padding(.trailing, 10).padding(.vertical, 4)
                .onSubmit {
                    let new = name.trimmingCharacters(in: .whitespaces)
                    guard Shelf.safe(new) != nil else { return }
                    Actions.perform("bar.save.\(new)")
                    if !bars.contains(new) { bars = (bars + [new]).sorted() }
                    (bar, name, naming) = (new, "", false)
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
}
