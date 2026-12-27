import SwiftUI

/// What a right click on one widget offers. All of it comes from the settings list and the widget's kind, so a new widget needs nothing here.
struct WidgetMenu {
    struct Entry { let setting: Setting, value: Any }
    /// `bar` is the one that was clicked.
    let name: String, bar: String, title: String, icon: String, entries: [Entry], actions: [(name: String, title: String)]
    /// A mistake in the settings is not something to hide, and has no page of its own.
    let isWidget: Bool
    /// In some bar by the person's wish. An extension that is there only while it is busy leaves by itself.
    let isPlaced: Bool
    /// An extension that is not among the buttons of the control center yet.
    let canMove: Bool
    /// Where the settings app has all about it.
    var options: String { isPlaced ? "settings.widget.\(name).\(bar)" : "settings.extensions.bar.\(name)" }
    /// Short enough to take in at once. Everything else is on the widget's page.
    static let most = 5

    init(_ name: String, _ config: Config) {
        let type = config.type(name)
        self.name = name
        bar = config.name
        isWidget = type != ProblemKind.name
        isPlaced = type != "extension" || config.bars.contains { $0.widgets.contains(name) }
        canMove = type == "extension" && isPlaced && !config.inControl.contains { $0.id == name }
        (title, icon) = isWidget ? SettingsModel.about(name, config) : ("Settings problem", "exclamationmark.triangle")
        // The widget's own settings first, in the order they are listed, then the shared ones. Only what a small panel can change in place,
        // and nothing the list keeps out of here.
        let list = (Extension.installed(name, config.dir)?.settings ?? SettingsList.of("widget." + type)) + SettingsList.shared(with: type)
        entries = Array(
            list.compactMap { setting -> Entry? in
                guard setting.inMenu, ["switch", "choice", "number"].contains(setting.type),
                    let value = config.style(name, setting.key) ?? setting.fallback, setting.problem(value) == nil
                else { return nil }
                return Entry(setting: setting, value: value)
            }.prefix(Self.most))
        actions = WidgetKinds.find(type).menu.compactMap { wanted in Actions.all.first { $0.name == wanted }.map { ($0.name, $0.title) } }
    }

    /// Puts a value, written as it stands in the file, under [widget.NAME].
    static func write(_ literal: String, to key: String, of widget: String, in file: SettingsFile) throws {
        guard let value = (try? Toml.parse("v = " + literal))?["v"] else { return }
        try file.edit { TomlEdit.set($0, ["widget", widget], key, value) }
    }
    /// The same as "Take out of the bar" in Settings, so it can be put back there.
    static func hide(_ widget: String, from bar: String, in file: URL) {
        let settings = SettingsModel(file: file)
        settings.picked = bar
        settings.move("w:" + widget, to: .out)
    }
    /// The same as the two switches of the extension in Settings.
    static func moveToControl(_ id: String, in file: URL) { SettingsModel(file: file).show(id, inBar: false, inControl: true) }
}

/// The small panel behind a right click on a widget, in the look of the bar's own menu.
enum WidgetMenuPanel: PanelKind {
    static let name = "widget", width: CGFloat? = 300
    static func view(_ request: PanelRequest) -> some View {
        let config = Skin.config ?? Config(user: [:], dir: Shelf.folder)
        // One view for each widget, so that nothing of the last one is left over.
        return Details(menu: WidgetMenu(request.widget, config)).id(request.widget)
    }

    struct Details: View {
        let menu: WidgetMenu
        /// What was changed here. The bar has it already, this panel reads the file only when it opens.
        @State private var changed: [String: Any] = [:]
        @State private var open: String?

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Symbol(name: menu.icon, size: 13).frame(width: 20)
                    Text(menu.title).font(face(13, .semibold)).lineLimit(1)
                }.padding(.horizontal, 10).padding(.vertical, 5)
                MenuLine()
                ForEach(menu.entries, id: \.setting.key) { control($0.setting, changed[$0.setting.key] ?? $0.value) }
                if !menu.entries.isEmpty { MenuLine() }
                ForEach(menu.actions, id: \.name) { action in
                    Row {
                        close()
                        Actions.perform(action.name, widget: menu.name)
                    } label: {
                        Text(action.title)
                    }
                }
                if menu.isWidget {
                    if menu.canMove {
                        Row {
                            guard let file = (NSApp.delegate as? PanelApp)?.file else { return }
                            close()
                            WidgetMenu.moveToControl(menu.name, in: file.url)
                        } label: {
                            Text("Move to Control Center")
                        }
                    }
                    if menu.isPlaced {
                        Row {
                            guard let file = (NSApp.delegate as? PanelApp)?.file else { return }
                            close()
                            WidgetMenu.hide(menu.name, from: menu.bar, in: file.url)
                        } label: {
                            Text("Hide from the bar")
                        }
                    }
                    Row {
                        Actions.perform(menu.options)
                    } label: {
                        Text("All options…")
                    }
                }
            }
            .scrollsWhenTall().padding(-6)
        }

        private func close() { (NSApp.delegate as? PanelApp)?.close() }
        private func put(_ setting: Setting, _ value: Any) {
            changed[setting.key] = value
            Bridges.current.put(setting.key, TomlEdit.literal(value), of: menu.name)
        }

        @ViewBuilder private func control(_ setting: Setting, _ value: Any) -> some View {
            switch setting.type {
            case "switch":
                let on = value as? Bool ?? false
                line(setting.name) { Switch(on: on, label: setting.name) { put(setting, !on) } }
            case "number": number(setting, value as? Double ?? setting.min)
            default: choice(setting, value as? String ?? "")
            }
        }
        private func line(_ title: String, @ViewBuilder _ end: () -> some View) -> some View {
            HStack {
                Text(title).lineLimit(1)
                Spacer(minLength: 6)
                end()
            }.padding(.horizontal, 10).padding(.vertical, 5)
        }
        private func number(_ setting: Setting, _ now: Double) -> some View {
            line(setting.name) {
                step("minus", "Less \(setting.name)", now > setting.min) { put(setting, max(setting.min, now - setting.step)) }
                Text(TomlEdit.literal(now)).monospacedDigit().frame(minWidth: 30)
                step("plus", "More \(setting.name)", now < setting.max) { put(setting, min(setting.max, now + setting.step)) }
            }
        }
        private func step(_ symbol: String, _ label: String, _ possible: Bool, _ action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Symbol(name: symbol, size: 10).frame(width: 24, height: 22).background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
            }.buttonStyle(Pressed()).disabled(!possible).opacity(possible ? 1 : 0.35).accessibilityLabel(label)
        }
        /// A few short words stand side by side. Longer lists fold out, like the looks in the bar's menu.
        @ViewBuilder private func choice(_ setting: Setting, _ now: String) -> some View {
            if setting.options.joined().count + 3 * setting.options.count <= 36 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(setting.name)
                    Segments(options: setting.options, value: now) { put(setting, $0) }
                }.padding(.horizontal, 10).padding(.vertical, 5)
            } else {
                Row {
                    open = open == setting.key ? nil : setting.key
                } label: {
                    HStack {
                        Text(setting.name).layoutPriority(1)
                        Spacer()
                        Text(SettingRow.spoken(now)).lineLimit(1).foregroundStyle(ink("on_surface_variant"))
                        Symbol(name: open == setting.key ? "chevron.down" : "chevron.right", size: 10)
                    }
                }
                if open == setting.key {
                    ForEach(setting.options, id: \.self) { option in
                        Row {
                            put(setting, option)
                        } label: {
                            HStack {
                                Text(SettingRow.spoken(option))
                                Spacer()
                                if option == now { Symbol(name: "checkmark", size: 11) }
                            }
                        }.padding(.leading, 14)
                    }
                }
            }
        }
    }
}
