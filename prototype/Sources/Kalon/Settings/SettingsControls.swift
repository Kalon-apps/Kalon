import SwiftUI

/// One setting on one line. It looks up the value, and the line below draws itself again only when that is another one.
struct SettingRow: View {
    @ObservedObject var m: SettingsModel
    let s: Setting, t: Target
    var body: some View {
        let own = m.own(t, s.key)
        SettingLine(m: m, s: s, t: t, own: own, value: own ?? m.inherited(t, s), idle: idle, prefix: m.prefix(t, s.key), skin: Skin.version).equatable()
    }
    /// An opacity without a background to fade cannot do anything: say so instead of sitting there.
    private var idle: Bool {
        guard s.key == "background_opacity", !t.isBar,
            let b = SettingsList.all.first(where: { $0.key == "background" && !$0.hidden && $0.places.contains("style") })
        else { return false }
        return ["none", ""].contains((t == .panel ? m.config.str("panel", "background") : (m.own(t, "background") ?? m.inherited(t, b)) as? String ?? "none"))
    }
}
extension SettingRow {
    /// "top_right" becomes "Top right".
    static func spoken(_ name: String) -> String {
        let words = name.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
/// Its name, its control, and a way back to the shared value.
private struct SettingLine: View, Equatable {
    let m: SettingsModel, s: Setting, t: Target, own: Any?, value: Any?, idle: Bool, prefix: LauncherPrefix?, skin: Int
    static func == (a: Self, b: Self) -> Bool {
        // These show something from elsewhere as well.
        !["action", "icons", "shown", "arrange"].contains(a.s.type) && a.t == b.t && a.s.key == b.s.key && a.s.name == b.s.name && a.idle == b.idle && a.prefix == b.prefix
            && a.skin == b.skin && text(a.own) == text(b.own) && text(a.value) == text(b.value)
    }
    private static func text(_ value: Any?) -> String? { value.map(TomlEdit.literal) }

    var body: some View {
        // Side by side where there is room, otherwise the control goes under its name.
        if s.type == "arrange" {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    label
                    Spacer()
                    reset(own)
                }
                ArrangeControl(setting: s, value: (value as? [Any] ?? []).compactMap { $0 as? String }) { put($0 as [Any]) }
            }.padding(14)
        } else {
            Beside {
                label
                end(own, value)
            }.padding(.horizontal, 14).padding(.vertical, 9).frame(minHeight: 44)
        }
    }
    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(s.name)
            if idle {
                Text("There is no box to fade yet. Choose a Background above first.").font(.system(size: 11)).foregroundStyle(ink("primary")).fixedSize(
                    horizontal: false, vertical: true)
            } else if !s.help.isEmpty {
                Text(s.help.prefix(1).uppercased() + s.help.dropFirst()).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(
                    horizontal: false, vertical: true)
            }
            if let prefix, !prefix.shares.isEmpty {
                Text("Shares \(prefix.text) with \(prefix.shares.joined(separator: " and "))").font(.system(size: 11)).foregroundStyle(
                    ink("on_surface_variant")
                ).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private func end(_ own: Any?, _ value: Any?) -> some View {
        HStack(spacing: 10) {
            if let prefix { PrefixBox(m: m, key: s.key, name: s.name, prefix: prefix) }
            control(value).opacity(idle ? 0.3 : own == nil && inherits ? 0.62 : 1).allowsHitTesting(!idle).help(own == nil && fromMain ? "From the main bar" : "")
            reset(own)
        }
    }
    /// The arrow that takes this one setting back.
    private func reset(_ own: Any?) -> some View {
        Button {
            m.set(t, s.key, ours ? s.fallback : nil)
        } label: {
            Symbol(name: "arrow.uturn.backward", size: 11).frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(ink("primary")).opacity(back(own) ? 1 : 0).disabled(!back(own)).help(
            fromMain ? "The same as the main bar again" : inherits ? "Use the shared setting again" : "Back to the look's own value")
    }
    private var ours: Bool { t.isLauncher }
    /// The launcher's file spells everything out, so there the arrow shows only when a value differs from its start value.
    private func back(_ own: Any?) -> Bool {
        guard let own else { return false }
        return !ours || s.fallback.map { TomlEdit.literal($0) != TomlEdit.literal(own) } ?? false
    }
    private var inherits: Bool {
        switch t {
        case .widget, .group, .state, .bars: true
        default: false
        }
    }
    private var fromMain: Bool { if case .bars = t { true } else { false } }
    private func put(_ v: Any?) { m.set(t, s.key, v) }

    @ViewBuilder private func control(_ v: Any?) -> some View {
        switch s.type {
        case "switch": Switch(on: v as? Bool ?? false) { put(!(v as? Bool ?? false)) }
        case "amount": Entry(value: (v as? Double).map(TomlEdit.literal) ?? "", width: 80) { if let n = Double($0) { put(n) } }
        case "shortcut": ShortcutControl(value: v as? String ?? "") { put($0) }
        case "hexcolor": ColorControl(value: Launcher.spec(v as? String ?? "")) { put(Launcher.hex($0)) }
        case "fontname": FontControl(value: (v as? String).flatMap { NSFont(name: $0, size: 12)?.familyName } ?? "system") { put(Launcher.face($0)) }
        case "number", "spacing": NumberControl(value: v, s: s, put: put)
        case "choice":
            s.options.count <= 3 && s.options.joined().count < 24
                ? AnyView(Segments(options: s.options, value: v as? String ?? "", put: put))
                : AnyView(menu(v as? String ?? "Not set", s.options.map { ($0, SettingRow.spoken($0)) }))
        case "color": ColorControl(value: v as? String ?? "", put: put)
        case "font": FontControl(value: v as? String ?? "", put: put)
        case "action":
            // Without a right click of its own a widget opens its menu, which is not the same as "Nothing".
            if s.key == "right_click", (v ?? m.config.root.get(["style", s.key])) == nil {
                ActionControl(value: "", unset: "Its own menu", put: put)
            } else {
                ActionControl(value: v as? String ?? m.config.root.get(["style", s.key]) as? String ?? "none", put: put)
            }
        case "symbol":
            HStack(spacing: 8) {
                if let n = v as? String { Symbol(name: n) }
                Entry(value: v as? String ?? "", width: 180) { put($0.isEmpty ? nil : $0) }
            }
        case "list":
            Entry(value: (v as? [Any] ?? []).compactMap { $0 as? String }.joined(separator: ", "), width: 260) { t in
                put(t.isEmpty ? nil : t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } as [Any])
            }
        case "screens": ScreensControl(value: v, put: put)
        case "folder": FolderControl(value: v as? String ?? "") { put($0) }
        case "shown": ShownControl(hidden: (v as? [Any] ?? []).compactMap { $0 as? String }) { put($0.isEmpty ? nil : $0 as [Any]) }
        case "icons": IconsControl(value: v as? Table ?? [:], m: m, t: t, key: s.key)
        default:
            Entry(value: s.shown(v as? String ?? ""), width: 260) { put(s.typed($0)) }
        }
    }
    private func menu(_ title: String, _ o: [(String, String)]) -> some View {
        Picked(title: SettingRow.spoken(title)) { ForEach(o, id: \.0) { i in Button(i.1) { put(i.0) } } }
    }
}

struct Picked<C: View>: View {
    let title: String
    var width: CGFloat = 170
    @ViewBuilder let items: C
    var body: some View {
        Menu {
            items
        } label: {
            HStack {
                Text(title).lineLimit(1)
                Spacer()
                Symbol(name: "chevron.up.chevron.down", size: 9)
            }.padding(.horizontal, 10).frame(width: width, height: 28).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7)).contentShape(
                Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }
}
/// A text field that saves on Return or when you leave it.
struct Entry: View {
    let value: String
    var width: CGFloat = 200
    var hint = ""
    let put: (String) -> Void
    @State private var draft = ""
    @FocusState private var on: Bool
    var body: some View {
        TextField("", text: $draft).textFieldStyle(.plain).focused($on).padding(.horizontal, 9).frame(width: width, height: 28)
            .background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7)).overlay(
                RoundedRectangle(cornerRadius: 7).strokeBorder(ink(on ? "primary" : "none"), lineWidth: 1.5)
            )
            // Fainter than the hint a text field draws itself, which reads like something typed.
            .overlay { if draft.isEmpty, !on { Text(hint).foregroundStyle(ink("on_surface/0.35")).allowsHitTesting(false).accessibilityHidden(true) } }
            .onAppear { draft = value }.onChange(of: value) { if !on { draft = $1 } }.onSubmit(save).onChange(of: on) { if !$1 { save() } }
    }
    private func save() { if draft != value { put(draft) } }
}
/// All screens, the main one, or some by their names.
struct ScreensControl: View {
    let value: Any?, put: (Any?) -> Void
    var body: some View {
        let wish = ((value as? [Any]) ?? [value ?? "all"]).compactMap { $0 as? String }
        let here = NSScreen.screens.map(\.localizedName).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let away = wish.filter { name in !["all", "main"].contains(name) && !here.contains { $0.localizedCaseInsensitiveContains(name) } }
        Picked(title: Self.title(wish), width: 190) {
            choice("All screens", wish.contains("all")) { put("all") }
            choice("Main screen", wish == ["main"]) { put("main") }
            Divider()
            ForEach(here, id: \.self) { name in
                choice(name, wish.contains { !["all", "main"].contains($0) && name.localizedCaseInsensitiveContains($0) }) { put(Self.turned(name, in: wish)) }
            }
            ForEach(away, id: \.self) { name in choice(name + " (not connected)", true) { put(Self.turned(name, in: wish)) } }
        }
    }
    private func choice(_ name: String, _ on: Bool, _ take: @escaping () -> Void) -> some View { Toggle(name, isOn: Binding(get: { on }, set: { _ in take() })) }
    static func title(_ wish: [String]) -> String {
        wish.contains("all") ? "All screens" : wish == ["main"] ? "Main screen" : wish.isEmpty ? "No screen" : wish.count == 1 ? wish[0] : "\(wish.count) screens"
    }
    /// One screen more or less. Without any it is on all of them again, because a bar that is nowhere would be a riddle.
    static func turned(_ name: String, in wish: [String]) -> Any {
        let named = wish.filter { !["all", "main"].contains($0) }
        let rest = named.filter { !name.localizedCaseInsensitiveContains($0) }
        let new = rest.count < named.count ? rest : named + [name]
        return new.isEmpty ? "all" as Any : new.count == 1 ? new[0] as Any : new as Any
    }
}
/// A folder, typed or picked. Empty is a choice as well.
struct FolderControl: View {
    let value: String, put: (String) -> Void
    var body: some View {
        HStack(spacing: 8) {
            Entry(value: value, width: 190, put: put)
            Button("Choose…") {
                let panel = NSOpenPanel()
                (panel.canChooseDirectories, panel.canChooseFiles, panel.prompt) = (true, false, "Use This Folder")
                if !value.isEmpty { panel.directoryURL = HomeFolder.full(value) }
                if panel.runModal() == .OK, let url = panel.url { put((url.path as NSString).abbreviatingWithTildeInPath) }
            }
        }
    }
}
struct NumberControl: View {
    let value: Any?, s: Setting, put: (Any?) -> Void
    @State private var moving: Double?
    private func step(_ p: Double) -> Double { ((s.min + p * (s.max - s.min)) / s.step).rounded() * s.step }
    var body: some View {
        let list = value as? [Any]
        let n = value as? Double ?? list?.first as? Double
        HStack(spacing: 10) {
            Slide(value: ((n ?? s.min) - s.min) / max(0.001, s.max - s.min), height: 6, live: false, rest: 1, moving: { moving = $0.map(step) }) {
                put(step($0))
            }.frame(width: 150).opacity(n == nil ? 0.4 : 1)
            Entry(
                value: moving.map(TomlEdit.literal) ?? list?.compactMap { ($0 as? Double).map(TomlEdit.literal) }.joined(separator: ", ") ?? n.map(
                    TomlEdit.literal) ?? "", width: s.type == "spacing" ? 110 : 56
            ) { t in
                let l = t.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                if l.isEmpty { put(nil) } else if l.count == 1 || s.type != "spacing" { put(l[0]) } else { put(l as [Any]) }
            }
        }
    }
}
struct Segments: View {
    let options: [String], value: String, put: (String) -> Void
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                Button {
                    put(o)
                } label: {
                    Text(o.prefix(1).uppercased() + o.dropFirst()).font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 24)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .foregroundStyle(ink(o == value ? "on_primary" : "on_surface")).background(
                        ink(o == value ? "primary" : "none"), in: RoundedRectangle(cornerRadius: 6))
            }
        }.padding(2).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 8))
    }
}
struct ColorControl: View {
    let value: String, put: (String?) -> Void
    @State private var open = false
    @State private var moving: Double?
    static let roles = [
        ("surface", "Surface"), ("surface_container", "Raised"), ("surface_container_high", "Raised more"), ("on_surface", "Text"),
        ("on_surface_variant", "Quiet text"), ("outline_variant", "Outline"), ("primary", "Accent"), ("on_primary", "On accent"), ("tertiary", "Second accent"),
        ("error", "Warning"),
    ]
    private var base: String { value.split(separator: "/").first.map(String.init) ?? "" }
    private var alpha: Double {
        let p = value.split(separator: "/")
        return p.count > 1 ? Double(p[1]) ?? 1 : 1
    }
    private func join(_ b: String, _ a: Double) -> String { a > 0.995 ? b : b + "/" + TomlEdit.literal((a * 100).rounded() / 100) }
    var body: some View {
        Button {
            open.toggle()
        } label: {
            HStack(spacing: 8) {
                swatch(value, 16)
                Text(
                    value.isEmpty
                        ? "Not set" : value == "none" ? "None" : (Self.roles.first { $0.0 == base }?.1 ?? base) + (alpha < 1 ? " \(Int(alpha * 100))%" : "")
                ).lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 8).frame(width: 170, height: 28).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7)).contentShape(
                Rectangle())
        }.buttonStyle(.plain).popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text("From your theme").font(.system(size: 11, weight: .semibold)).foregroundStyle(ink("on_surface_variant"))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 6), count: 2), alignment: .leading, spacing: 4) {
                    ForEach(Self.roles, id: \.0) { r in
                        Button {
                            put(join(r.0, alpha))
                        } label: {
                            HStack(spacing: 7) {
                                swatch(r.0, 18)
                                Text(r.1).font(.system(size: 12))
                                Spacer(minLength: 0)
                            }.padding(4).background(ink(base == r.0 ? "on_surface/0.1" : "none"), in: RoundedRectangle(cornerRadius: 6)).contentShape(
                                Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                HStack {
                    Text("Opacity")
                    Slide(value: alpha, height: 6, live: false, rest: 1, moving: { moving = $0 }) {
                        put(join(base.isEmpty || base == "none" ? "on_surface" : base, max(0.01, $0)))
                    }
                    Text("\(Int((moving ?? alpha) * 100))%").monospacedDigit().frame(width: 38, alignment: .trailing)
                }
                HStack {
                    Text("Own colour")
                    Spacer()
                    Entry(value: base.hasPrefix("#") ? base : "", width: 90) { t in
                        let h = t.hasPrefix("#") ? t : "#" + t
                        if Theme.hex(h) != nil, h.count == 7 { put(join(h, alpha)) }
                    }
                    Button("None") {
                        put("none")
                        open = false
                    }
                }
            }.font(.system(size: 12)).foregroundStyle(ink("on_surface")).padding(14).frame(width: 242).background(ink("surface"))
        }
    }
    private func swatch(_ c: String, _ z: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(ink(c)).frame(width: z, height: z).overlay(
            RoundedRectangle(cornerRadius: 5).strokeBorder(ink("on_surface/0.25")))
    }
}
struct FontControl: View {
    let value: String, put: (String?) -> Void
    @State private var open = false
    @State private var search = ""
    static let families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }
    var body: some View {
        Button {
            open.toggle()
        } label: {
            HStack {
                Text(value.isEmpty ? "Same as the bar" : title(value)).lineLimit(1)
                Spacer()
                Symbol(name: "chevron.up.chevron.down", size: 9)
            }.padding(.horizontal, 10).frame(width: 216, height: 28).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7)).contentShape(
                Rectangle())
        }
        .buttonStyle(.plain).popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(spacing: 8) {
                TextField("Search fonts", text: $search).textFieldStyle(.roundedBorder)
                Scroller {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(
                            (["system", "mono", "rounded"] + Self.families).filter { search.isEmpty || title($0).localizedCaseInsensitiveContains(search) },
                            id: \.self
                        ) { f in
                            Row {
                                put(f)
                                open = false
                            } label: {
                                HStack {
                                    Text(title(f)).font(["system", "mono", "rounded"].contains(f) ? .system(size: 13) : .custom(f, size: 13)).lineLimit(1)
                                    Spacer()
                                    if f == value { Symbol(name: "checkmark", size: 10) }
                                }
                            }
                        }
                    }
                }
            }.padding(10).frame(width: 300, height: 340).foregroundStyle(ink("on_surface")).background(ink("surface"))
        }
    }
    private func title(_ f: String) -> String { ["system": "System", "mono": "System mono", "rounded": "System rounded"][f] ?? f }
}
struct ActionControl: View {
    let value: String
    /// What to show while nothing is chosen.
    var unset: String? = nil
    let put: (String?) -> Void
    @State private var custom = false
    var body: some View {
        let known = Actions.choice(value)
        VStack(alignment: .trailing, spacing: 6) {
            let none = value.isEmpty ? unset : nil
            Picked(title: known?.title ?? none ?? "Own command", width: 240) {
                ForEach(Actions.choices.filter { $0.name != "launcher.open" || LauncherApp.installed }, id: \.name) { choice in
                    Button(choice.title) {
                        custom = false
                        put(choice.name)
                    }
                }
                Divider()
                Button("Own command…") { custom = true }
            }
            if custom || (known == nil && none == nil) { Entry(value: known == nil ? value : "", width: 240) { if !$0.isEmpty { put($0) } } }
        }
    }
}
/// App name to symbol, one per line.
/// One switch for each icon in the menu bar.
struct ShownControl: View {
    let hidden: [String], put: ([String]) -> Void
    var body: some View {
        VStack(alignment: .trailing, spacing: 9) {
            ForEach(SeenIcon.all(hidden: hidden)) { icon in
                let off = icon.isHidden(by: hidden)
                HStack(spacing: 10) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(icon.name).lineLimit(1)
                        if !icon.hint.isEmpty { Text(icon.hint).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1) }
                    }
                    Image(nsImage: icon.picture(Skin.config!, size: 16, color: Skin.theme.color("on_surface"))).frame(width: 26, height: 18)
                        .opacity(off ? 0.4 : 1)
                    Switch(on: !off, label: icon.name) { put(hidden.filter { ![icon.id, icon.name, icon.bundle].contains($0) } + (off ? [] : [icon.id])) }
                }
            }
        }.frame(maxWidth: 280, alignment: .trailing)
    }
}
struct IconsControl: View {
    let value: Table
    @ObservedObject var m: SettingsModel
    let t: Target, key: String
    @State private var app = ""
    @State private var icon = ""
    private var table: Target {
        if case .widget(let w) = t { return .state(w, key) }
        return t
    }
    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(value.keys.sorted(), id: \.self) { k in
                HStack {
                    Text(k)
                    Symbol(name: value[k] as? String ?? "")
                    Entry(value: value[k] as? String ?? "", width: 150) { m.set(table, k, $0.isEmpty ? nil : $0) }
                    Button {
                        m.set(table, k, nil)
                    } label: {
                        Symbol(name: "minus.circle", size: 12)
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                TextField("App name", text: $app).frame(width: 110)
                TextField("SF Symbol", text: $icon).frame(width: 130)
                Button("Add") {
                    m.set(table, app, icon)
                    app = ""
                    icon = ""
                }.disabled(app.isEmpty || NSImage(systemSymbolName: icon, accessibilityDescription: nil) == nil)
            }.textFieldStyle(.roundedBorder).font(.system(size: 12))
        }
    }
}
/// A name and its control next to each other, or the control below where there is no room.
private struct Beside: SwiftUI.Layout {
    private static let space: CGFloat = 14, below: CGFloat = 8, least: CGFloat = 170
    private func sizes(_ width: CGFloat, _ views: Subviews) -> (name: CGSize, control: CGSize, beside: Bool) {
        let control = views[1].sizeThatFits(.unspecified)
        let left = width - control.width - Self.space
        let beside = left >= Self.least
        return (views[0].sizeThatFits(.init(width: beside ? left : width, height: nil)), control, beside)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 500, height: 0)).width
        let (name, control, beside) = sizes(width, subviews)
        return CGSize(width: width, height: beside ? max(name.height, control.height) : name.height + Self.below + control.height)
    }
    func placeSubviews(in box: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (name, control, beside) = sizes(box.width, subviews)
        subviews[0].place(at: CGPoint(x: box.minX, y: beside ? box.midY - name.height / 2 : box.minY), proposal: .init(name))
        subviews[1].place(
            at: CGPoint(x: box.maxX - control.width, y: beside ? box.midY - control.height / 2 : box.maxY - control.height), proposal: .init(control))
    }
}
/// Tiles of the same width in rows. For a handful of them; many want a LazyVGrid, which makes only those on screen.
struct Tiles: SwiftUI.Layout {
    let columns: Int
    var spacing: CGFloat = 12
    private func row(_ width: CGFloat, _ views: Subviews) -> (wide: CGFloat, heights: [CGFloat]) {
        let wide = max(1, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let all = views.map { $0.sizeThatFits(.init(width: wide, height: nil)).height }
        return (wide, stride(from: 0, to: all.count, by: columns).map { all[$0..<min($0 + columns, all.count)].max() ?? 0 })
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 600, height: 0)).width
        let heights = row(width, subviews).heights
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1)))
    }
    func placeSubviews(in box: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (wide, heights) = row(box.width, subviews)
        var y = box.minY
        for (line, height) in heights.enumerated() {
            for at in line * columns..<min((line + 1) * columns, subviews.count) {
                subviews[at].place(at: CGPoint(x: box.minX + CGFloat(at % columns) * (wide + spacing), y: y), proposal: .init(width: wide, height: height))
            }
            y += height + spacing
        }
    }
}
struct Card<C: View>: View {
    var title = ""
    @ViewBuilder let content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4) }
            VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading).background(
                ink("on_surface/0.04"), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
/// One row for each setting, with a thin line between.
struct SettingRows: View {
    @ObservedObject var m: SettingsModel
    let list: [Setting], t: Target
    var body: some View {
        ForEach(Array(list.enumerated()), id: \.element.key) { index, setting in
            if index > 0 { Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14) }
            SettingRow(m: m, s: setting, t: t).id("\(t)\(setting.key)")
        }
    }
}
/// The one switch between the everyday settings and all of them. It counts for every page.
struct EverythingButton: View {
    let more: Int
    @AppStorage("everything") private var everything = false
    var body: some View {
        if more > 0 || everything {
            Button {
                everything.toggle()
            } label: {
                HStack(spacing: 7) {
                    Symbol(name: everything ? "chevron.up" : "chevron.down", size: 10)
                    Text(everything ? "Show fewer settings" : "Show every setting (\(more) more)")
                }.padding(.vertical, 4).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(ink("primary")).padding(.leading, 4)
        }
    }
}
/// The settings of one place, under their section titles. Built entirely from the settings list.
struct SettingCards: View {
    @ObservedObject var m: SettingsModel
    let list: [Setting], t: Target
    var title = ""
    /// When given, only these count as everyday settings here.
    var basics: Set<String>?
    /// Whether the way to all settings stands below. One on a page is enough.
    var folds = true
    @AppStorage("everything") private var everything = false
    var body: some View {
        // The everyday ones first. The rest unfold, and anything you have already changed always shows.
        let all = list.filter { !$0.hidden }
        let shown = all.filter { everything || (basics?.contains($0.key) ?? !$0.advanced) || m.own(t, $0.key) != nil }
        ForEach(shown.map(\.section).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { section in
            Card(title: section.isEmpty ? title : section) { SettingRows(m: m, list: shown.filter { $0.section == section }, t: t) }
        }
        if folds { EverythingButton(more: all.count - shown.count) }
    }
}

/// Which things show, and in what order. Click to switch one on or off, drag to move it.
struct ArrangeControl: View {
    let setting: Setting, value: [String], put: ([String]) -> Void
    @StateObject private var carry = Carry()
    @State private var order: [String]?
    var body: some View {
        let shown = order ?? value
        CarryArea(carry: carry) {
            shown
        } over: { item, spot in
            let new = Self.moved(item, to: spot, in: shown, carry.frames)
            if new != shown { withAnimation(.snappy(duration: Motion.still ? 0 : 0.22)) { order = new } }
        } drop: {
            if let order, order != value { put(order) }
            return nil
        } held: { name in
            chip(name, on: true).background(ink("surface_container_high"), in: Capsule())
        } content: {
            Flow(spacing: 7) {
                ForEach(shown, id: \.self) { chip($0, on: true).slot($0, in: carry, radius: 15) }
                ForEach(setting.options.filter { !shown.contains($0) }, id: \.self) { chip($0, on: false) }
            }
        }
        .onChange(of: carry.item) { if carry.item == nil { order = nil } }
    }
    /// The list with one thing where the pointer is: in front of the first one whose middle comes after it, reading line by line.
    static func moved(_ item: String, to spot: CGPoint, in list: [String], _ frames: [String: CGRect]) -> [String] {
        var new = list.filter { $0 != item }
        let next = new.firstIndex { name in
            guard let box = frames[name] else { return false }
            return spot.y < box.minY || (spot.y <= box.maxY && spot.x < box.midX)
        }
        new.insert(item, at: next ?? new.count)
        return new
    }
    private func chip(_ name: String, on: Bool) -> some View {
        let about = Self.about(setting, name)
        return Button {
            withAnimation(.snappy) { put(on ? value.filter { $0 != name } : value + [name]) }
        } label: {
            HStack(spacing: 7) {
                Symbol(name: about.icon, size: 11).frame(width: 16)
                Text(about.title)
                Symbol(name: on ? "xmark" : "plus", size: 8).opacity(0.6)
            }.font(.system(size: 12, weight: on ? .medium : .regular)).padding(.horizontal, 11).frame(height: 30).contentShape(Capsule())
        }.buttonStyle(.plain).foregroundStyle(ink(on ? "on_surface" : "on_surface_variant")).background(ink(on ? "on_surface/0.1" : "none"), in: Capsule())
            .overlay(Capsule().strokeBorder(ink(on ? "none" : "outline_variant"), style: StrokeStyle(lineWidth: 1, dash: on ? [] : [3, 3])))
            .help(on ? "Take out \(about.title)" : "Add \(about.title)")
    }
    static func about(_ setting: Setting, _ name: String) -> (title: String, icon: String) {
        switch setting.key {
        case "show" where setting.places.contains("widget.modes"): Mode.find(name).map { ($0.title, $0.icon) } ?? (name, "questionmark")
        case "pages": ControlPage.find(name).map { ($0.title, $0.icon) } ?? (name, "questionmark")
        case "show": PopUpKind.find(name).map { ($0.title, $0.icon) } ?? (name, "questionmark")
        case "shortcuts": Shortcut.find(name).map { ($0.title, $0.state().icon) } ?? (name, "questionmark")
        default: HomeCard(rawValue: name).map(\.about) ?? (name, "questionmark")
        }
    }
}
