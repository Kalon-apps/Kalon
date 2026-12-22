import SwiftUI

/// The settings app: a normal window that edits the same file you can edit by hand.
final class SettingsApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let m: SettingsModel; var window: NSWindow!
    static var shared: SettingsApp!
    init(_ m: SettingsModel) { self.m = m }

    static func main(_ file: URL, page: String) -> Never {
        let m = SettingsModel(file: file); shared = SettingsApp(m); shared.go(page)
        let app = NSApplication.shared; app.setActivationPolicy(.regular); app.delegate = shared; app.run(); exit(0)
    }
    /// "look", "widget.weather", ...
    func go(_ page: String) {
        let p = page.split(separator: ".", maxSplits: 1).map(String.init); if p.first != "open" { m.query = "" }
        if ["widget", "group"].contains(p.first), p.count == 2 { m.widget = page; m.page = "widgets" } else if Page.all.contains(where: { $0.id == p.first }) { m.page = p[0] }
    }
    func applicationDidFinishLaunching(_: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "dbar Settings"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true; window.minSize = NSSize(width: 700, height: 480); window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsWindow(m: m)); window.delegate = self; if !CommandLine.arguments.contains("--snapshot") { window.center(); window.setFrameAutosaveName("dbar.settings") }; menus()
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), args.count > i + 3, let w = Double(args[i + 2]), let h = Double(args[i + 3]) { snapshot(args[i + 1], NSSize(width: w, height: h)); return }
        window.makeKeyAndOrderFront(nil); NSApp.activate()
        DistributedNotificationCenter.default().addObserver(forName: .init("dbar.page"), object: nil, queue: .main) { [weak self] n in self?.go(n.object as? String ?? ""); self?.window.makeKeyAndOrderFront(nil) }
    }
    /// Draws the page to a picture without opening a window. For checking the design: --snapshot FILE WIDTH HEIGHT
    private func snapshot(_ file: String, _ size: NSSize) {
        window.setContentSize(size); if let i = CommandLine.arguments.firstIndex(of: "--find") { m.query = CommandLine.arguments[i + 1] }; if let i = CommandLine.arguments.firstIndex(of: "--pick") { m.pick(URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [window] in
            let v = window!.contentView!; v.layoutSubtreeIfNeeded()
            let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file)); exit(0)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
    private func menus() {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector?, String, AnyObject?)]) { let i = NSMenuItem(), s = NSMenu(title: title); for x in items { let e = NSMenuItem(title: x.0, action: x.1, keyEquivalent: x.2); e.target = x.3; s.addItem(e) }; i.submenu = s; bar.addItem(i) }
        add("dbar Settings", [("Close", #selector(NSWindow.performClose(_:)), "w", nil), ("Quit", #selector(NSApplication.terminate(_:)), "q", nil)])
        add("Edit", [("Undo change", #selector(SettingsModel.undo), "z", m), ("Search settings", #selector(SettingsModel.startSearch), "f", m), ("Cut", #selector(NSText.cut(_:)), "x", nil), ("Copy", #selector(NSText.copy(_:)), "c", nil), ("Paste", #selector(NSText.paste(_:)), "v", nil), ("Select All", #selector(NSText.selectAll(_:)), "a", nil)])
        NSApp.mainMenu = bar
    }
}

struct Page: Identifiable {
    let id: String, name: String, icon: String, about: String, words: String
    static let all = [
        Page(id: "layout", name: "Layout", icon: "rectangle.3.group", about: "What is in the bar, and where.", words: "position screen edge top bottom left right order add remove move widgets group"),
        Page(id: "look", name: "Look", icon: "paintbrush", about: "Applies to the whole bar. Any widget can still differ.", words: "theme style appearance bar"),
        Page(id: "widgets", name: "Widgets", icon: "slider.horizontal.3", about: "Each widget's own options, and where it differs from the rest.", words: "options"),
        Page(id: "colors", name: "Colours", icon: "photo.on.rectangle", about: "From your wallpaper, or a fixed palette.", words: "theme palette wallpaper background picture dark light ink"),
        Page(id: "extensions", name: "Extensions", icon: "puzzlepiece.extension", about: "More widgets, made by anyone.", words: "plugins install raymarch store"),
    ]
}

struct SettingsWindow: View {
    @ObservedObject var m: SettingsModel
    var body: some View { GeometryReader { g in content(narrow: g.size.width < 860) } }
    @ViewBuilder private func content(narrow: Bool) -> some View {
        let page = Page.all.first { $0.id == m.page } ?? Page.all[0]
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Page.all) { p in
                    Button { m.query = ""; m.page = p.id } label: { HStack(spacing: 10) { Symbol(name: p.icon, size: 13).frame(width: 20); if !narrow { Text(p.name).fontWeight(.medium); Spacer() } }.padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help(p.name).foregroundStyle(ink(p.id == m.page && m.query.isEmpty ? "on_primary" : "on_surface")).background(ink(p.id == m.page && m.query.isEmpty ? "primary" : "none"), in: RoundedRectangle(cornerRadius: 9))
                }
                Spacer()
                if let p = m.problem { HStack(alignment: .top, spacing: 7) { Symbol(name: "exclamationmark.triangle.fill", size: 11); if !narrow { Text(p).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true) } }.foregroundStyle(ink("error")).padding(10).help(p) }
                Row { m.undo() } label: { side("Undo", "arrow.uturn.backward", narrow) }.help("Undo the last change").disabled(!m.canUndo).opacity(m.canUndo ? 1 : 0.4)
                Row { NSWorkspace.shared.open(m.file) } label: { side("Settings file", "doc.text", narrow) }.help("Open the settings file")
            }.padding(narrow ? 10 : 12).padding(.top, 34).frame(width: narrow ? 62 : 196).background(ink("on_surface/0.04"))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 16) { VStack(alignment: .leading, spacing: 3) { Text(m.query.isEmpty ? page.name : "Search").font(.system(size: 22, weight: .bold)); Text(m.query.isEmpty ? page.about : "Change a setting right here, or open its page.").foregroundStyle(ink("on_surface_variant")) }; Spacer(minLength: 0); SearchField(m: m) }.padding(.horizontal, 26).padding(.top, 34).padding(.bottom, 16)
                if !m.query.trimmingCharacters(in: .whitespaces).isEmpty { scroll { ResultsPage(m: m) } } else { switch m.page {
                case "look": scroll { LookPage(m: m) }
                case "widgets": WidgetsPage(m: m, narrow: narrow)
                case "colors": scroll { ColorsPage(m: m) }
                case "extensions": scroll { ExtensionsPage(m: m) }
                default: scroll { LayoutPage(m: m) }
                } }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.font(.system(size: 13)).foregroundStyle(ink("on_surface")).background(ink("surface")).ignoresSafeArea().tint(ink("primary")).environment(\.colorScheme, Skin.theme.dark ? .dark : .light)
            .overlay(alignment: .bottom) { if let w = m.working ?? m.note { HStack(spacing: 8) { if m.working != nil { ProgressView().controlSize(.small) }; Text(w) }.padding(.horizontal, 16).padding(.vertical, 10).background(ink("surface_container_high"), in: Capsule()).padding(18).onTapGesture { m.note = nil } } }
    }
    private func side(_ t: String, _ icon: String, _ narrow: Bool) -> some View { HStack(spacing: 10) { Symbol(name: icon, size: 12).frame(width: 20); if !narrow { Text(t) } } }
    private func scroll<C: View>(@ViewBuilder _ c: () -> C) -> some View { ScrollView { VStack(alignment: .leading, spacing: 20) { c() }.padding(.horizontal, 26).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .leading) } }
}

// MARK: Layout
struct LayoutPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        let l = m.lanes(), side = ["left", "right"].contains(m.config.str("bar", "position"))
        Card(title: "Screen edge") {
            HStack(spacing: 14) {
                ForEach(["top", "bottom", "left", "right"], id: \.self) { p in
                    let on = m.config.str("bar", "position") == p
                    Button { m.set(.bar, "position", p) } label: {
                        VStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 6).fill(ink("on_surface/0.06")).frame(width: 92, height: 58)
                                .overlay(alignment: ["top": .top, "bottom": .bottom, "left": .leading, "right": .trailing][p]!) { RoundedRectangle(cornerRadius: 2).fill(ink(on ? "primary" : "on_surface/0.35")).frame(width: p == "left" || p == "right" ? 7 : nil, height: p == "left" || p == "right" ? nil : 7).padding(3) }
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1))
                            Text(p.capitalized).font(.system(size: 12, weight: on ? .semibold : .regular))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(16)
        }
        Card(title: "In the bar") {
            HStack(alignment: .top, spacing: 12) {
                ForEach(SettingsModel.sides, id: \.self) { s in Lane(m: m, side: s, title: side ? ["left": "Top", "center": "Middle", "right": "Bottom"][s]! : s.capitalized, entries: l[s]!) }
            }.padding(14)
            Text("Drag to move. Click a widget to change it. Right-click for more.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).padding([.horizontal, .bottom], 16)
        }
        Card(title: "Not in the bar") {
            Drop(m: m, place: .out) {
                Flow(spacing: 8) { ForEach(m.available, id: \.self) { w in Chip(m: m, w: w, inBar: false) }
                    Menu { Button("Another clock") { m.add("clock") }; Button("Space") { m.add("spacer") }; Button("Text or button") { m.add("text") } } label: { HStack(spacing: 7) { Symbol(name: "plus", size: 10); Text("New") }.padding(.horizontal, 12).frame(height: 32).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ink("on_surface/0.3"), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))).contentShape(Rectangle()) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    if m.available.isEmpty { Text("Everything is in the bar.").foregroundStyle(ink("on_surface_variant")) } }.padding(14).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            }
        }
    }
}
/// An area that accepts a dragged widget or group.
struct Drop<C: View>: View {
    @ObservedObject var m: SettingsModel; let place: SettingsModel.Place; @ViewBuilder let content: C; @State private var over = false
    var body: some View {
        content.contentShape(Rectangle()).background(ink(over ? "primary/0.12" : "none"), in: RoundedRectangle(cornerRadius: 10))
            .dropDestination(for: String.self) { items, _ in if let i = items.first, i.hasPrefix("w:") || i.hasPrefix("g:") { withAnimation(.snappy) { m.move(i, to: place) }; return true }; return false } isTargeted: { over = $0 }
    }
}
struct Lane: View {
    @ObservedObject var m: SettingsModel; let side: String, title: String, entries: [SettingsModel.Entry]
    var body: some View {
        Drop(m: m, place: .end(side)) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(ink("on_surface_variant"))
                ForEach(entries) { e in
                    if let g = e.group { box(g, e) } else if let w = e.widgets.first { Drop(m: m, place: .before("w:" + w)) { Chip(m: m, w: w, inBar: true, wide: true) } }
                }
                if entries.isEmpty { Text("Drop here").font(.system(size: 12)).foregroundStyle(ink("on_surface/0.35")).frame(maxWidth: .infinity, minHeight: 40).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ink("on_surface/0.2"), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))) }
                Spacer(minLength: 0)
            }.padding(10).frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ink("on_surface/0.1")))
        }
    }
    private func box(_ g: String, _ e: SettingsModel.Entry) -> some View {
        Drop(m: m, place: .inGroup(g)) {
            VStack(alignment: .leading, spacing: 5) {
                HStack { Symbol(name: "rectangle.3.group", size: 10); Text(g).font(.system(size: 11, weight: .semibold)); Spacer() }.foregroundStyle(ink("on_surface_variant")).contentShape(Rectangle())
                    .onTapGesture { m.widget = "group." + g; m.page = "widgets" }
                ForEach(e.widgets, id: \.self) { w in Drop(m: m, place: .before("w:" + w)) { Chip(m: m, w: w, inBar: true, wide: true) } }
                if e.widgets.isEmpty { Text("Drop widgets here").font(.system(size: 11)).foregroundStyle(ink("on_surface/0.4")).frame(maxWidth: .infinity, minHeight: 26) }
            }.padding(8).background(ink("on_surface/0.05"), in: RoundedRectangle(cornerRadius: 10))
        }.draggable("g:" + g).contextMenu { Button("Change its look…") { m.widget = "group." + g; m.page = "widgets" }; Button("Split up") { m.ungroup(g) }; moves("g:" + g) }
    }
    @ViewBuilder private func moves(_ i: String) -> some View { Divider(); ForEach(SettingsModel.sides, id: \.self) { s in Button("Move to \(s)") { m.move(i, to: .end(s)) } } }
}
struct Chip: View {
    @ObservedObject var m: SettingsModel; let w: String, inBar: Bool; var wide = false; @State private var over = false
    var body: some View {
        let a = SettingsModel.about(w, m.config)
        HStack(spacing: 8) {
            Symbol(name: a.icon, size: 12).frame(width: 18); Text(a.name).lineLimit(1); if wide { Spacer(minLength: 0) }
            if inBar { Button { withAnimation(.snappy) { m.move("w:" + w, to: .out) } } label: { Symbol(name: "xmark", size: 9).frame(width: 16, height: 16).contentShape(Rectangle()) }.buttonStyle(.plain).opacity(over ? 0.7 : 0).help("Take out of the bar") }
            else { Button { withAnimation(.snappy) { m.move("w:" + w, to: .end("right")) } } label: { Symbol(name: "plus", size: 10).frame(width: 16, height: 16).contentShape(Rectangle()) }.buttonStyle(.plain).help("Add to the bar") }
        }.padding(.horizontal, 10).frame(height: 32).background(ink("surface"), in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ink(over ? "primary" : "outline_variant")))
            .contentShape(Rectangle()).onHover { over = $0 }.onTapGesture { m.widget = "widget." + w; m.page = "widgets" }.draggable("w:" + w)
            .contextMenu {
                Button("Options…") { m.widget = "widget." + w; m.page = "widgets" }
                if inBar, m.config.groupOf[w] == nil { Button("Put in a new group") { m.group(w) } }
                Divider(); ForEach(SettingsModel.sides, id: \.self) { s in Button("Move to \(s)") { m.move("w:" + w, to: .end(s)) } }
                if inBar { Button("Take out of the bar") { m.move("w:" + w, to: .out) } }
                if m.canDelete(w) { Button("Delete") { m.delete(w) } }
            }
    }
}
/// Lays items out in rows, wrapping like text.
struct Flow: SwiftUI.Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal p: ProposedViewSize, subviews v: Subviews, cache: inout ()) -> CGSize { place(v, p.width ?? 600).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews v: Subviews, cache: inout ()) { for (i, p) in place(v, b.width).points.enumerated() { v[i].place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) } }
    private func place(_ v: Subviews, _ w: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, out: [CGPoint] = []
        for s in v { let z = s.sizeThatFits(.unspecified); if x > 0, x + z.width > w { x = 0; y += row + spacing; row = 0 }; out.append(CGPoint(x: x, y: y)); x += z.width + spacing; row = max(row, z.height) }
        return (out, CGSize(width: w, height: y + row))
    }
}

// MARK: Look
struct LookPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        Card(title: "Start from") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(m.names("looks", "toml"), id: \.self) { n in
                    let on = m.config.str("bar", "look") == n
                    Button { m.use(look: n) } label: { VStack(spacing: 7) { LookPreview(m: m, name: n).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1)); Text(n.capitalized).font(.system(size: 12, weight: on ? .semibold : .regular)) }.contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }.padding(14)
        }
        Segments(options: ["bar", "text and boxes", "panels"], value: m.lookPart) { m.lookPart = $0 }
        switch m.lookPart {
        case "bar": SettingCards(m: m, list: SettingsList.of("bar"), t: .bar)
        case "panels": SettingCards(m: m, list: SettingsList.of("panel"), t: .panel)
        default: SettingCards(m: m, list: SettingsList.of("style"), t: .style)
        }
    }
}
/// A small drawing of a look, from its real settings and your real colours.
struct LookPreview: View {
    @ObservedObject var m: SettingsModel; let name: String
    var body: some View {
        let u = (try? Toml.parse((try? String(contentsOf: m.found("looks/\(name).toml"), encoding: .utf8)) ?? "")) ?? [:], c = u.merged(over: SettingsList.defaults)
        let n = { (t: String, k: String) in CGFloat(c.get([t, k]) as? Double ?? 0) }, s = { (t: String, k: String) in c.get([t, k]) as? String ?? "none" }
        let h = n("bar", "thickness") * 0.62, pill = h - n("style", "inset") * 1.24 - 1
        RoundedRectangle(cornerRadius: 9).fill(LinearGradient(colors: [ink("primary/0.35"), ink("tertiary/0.22")], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(height: 74).overlay(alignment: .top) {
            HStack(spacing: max(3, n("bar", "gap") * 0.6)) {
                block(3, pill, s, n, accent: c.get(["widget", "workspaces", "focused", "background"]) as? String ?? "primary"); block(2, pill, s, n); Spacer(); block(2, pill, s, n); block(1, pill, s, n)
            }.padding(.horizontal, 7).frame(height: h).background(ink(s("bar", "background")), in: RoundedRectangle(cornerRadius: n("bar", "radius") * 0.62))
                .overlay(RoundedRectangle(cornerRadius: n("bar", "radius") * 0.62).strokeBorder(ink(s("bar", "border")))).padding(.top, n("bar", "margin") * 0.8).padding(.horizontal, n("bar", "margin_ends") * 0.6)
        }.clipShape(RoundedRectangle(cornerRadius: 9))
    }
    private func block(_ k: Int, _ h: CGFloat, _ s: (String, String) -> String, _ n: (String, String) -> CGFloat, accent: String? = nil) -> some View {
        HStack(spacing: 4) { ForEach(0..<k, id: \.self) { i in RoundedRectangle(cornerRadius: 2).fill(ink(i == 1 && accent != nil ? (accent == "none" ? "primary" : accent!) : "on_surface/0.55")).frame(width: i == 1 && accent != nil ? 9 : 7, height: i == 1 && accent != nil ? 9 : 5) } }
            .padding(.horizontal, 7).frame(height: h).background(ink(s("style", "background")), in: RoundedRectangle(cornerRadius: min(h / 2 - 0.5, n("style", "radius") * 0.62))).overlay(RoundedRectangle(cornerRadius: min(h / 2 - 0.5, n("style", "radius") * 0.62)).strokeBorder(ink(s("style", "border"))))
    }
}

// MARK: Widgets
struct WidgetsPage: View {
    @ObservedObject var m: SettingsModel; var narrow = false; @State private var state = "focused"
    var body: some View {
        let l = m.lanes(), groups = SettingsModel.sides.flatMap { l[$0]!.compactMap(\.group) }, shown = m.config.widgets
        let pick = m.widget.contains(".") ? m.widget : "widget." + m.widget, name = String(pick.split(separator: ".", maxSplits: 1)[1])
        HStack(alignment: .top, spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: 2) {
                head("In the bar"); ForEach(shown, id: \.self) { item("widget." + $0, SettingsModel.about($0, m.config), pick) }
                if !groups.isEmpty { head("Groups"); ForEach(groups, id: \.self) { item("group." + $0, ($0, "rectangle.3.group"), pick) } }
                if !m.available.isEmpty { head("Not in the bar"); ForEach(m.available, id: \.self) { item("widget." + $0, SettingsModel.about($0, m.config), pick) } }
            }.padding(.leading, 20).padding(.trailing, 8).padding(.bottom, 24) }.frame(width: narrow ? 164 : 196).scrollIndicators(.never)
            ScrollView { VStack(alignment: .leading, spacing: 20) {
                if pick.hasPrefix("group.") {
                    title(name, "rectangle.3.group", "Text settings here reach every widget in the group. The box is the group's own.")
                    SettingCards(m: m, list: SettingsList.of("group"), t: .group(name))
                } else {
                    let type = m.config.type(name), a = SettingsModel.about(name, m.config), ext = Extension.installed(name, m.dir)
                    title(a.name, a.icon, ext?.about ?? "Faded values come from \(m.config.groupOf[name].map { "the group “\($0)” or " } ?? "")the whole bar's look.")
                    SettingCards(m: m, list: (ext?.settings ?? SettingsList.of("widget." + type)), t: .widget(name), title: "Options")
                    if type == "workspaces" {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Each kind of workspace").font(.system(size: 14, weight: .semibold))
                            Segments(options: ["Current", "In use", "Empty"], value: ["focused": "Current", "occupied": "In use", "empty": "Empty"][state]!) { state = ["Current": "focused", "In use": "occupied", "Empty": "empty"][$0]! }
                        }
                        Card { ForEach(Array(SettingsList.of("state").filter { !$0.hidden }.enumerated()), id: \.element.key) { i, s in if i > 0 { Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14) }; SettingRow(m: m, s: s, t: .state(name, state)).id(state + s.key) } }
                        Text("All workspaces").font(.system(size: 14, weight: .semibold))
                    }
                    SettingCards(m: m, list: SettingsList.shared(with: type), t: .widget(name))
                    if m.canDelete(name) { Button("Delete this widget") { m.delete(name) } }
                }
            }.padding(.horizontal, 18).padding(.bottom, 30).id(pick) }
        }
    }
    private func title(_ n: String, _ i: String, _ d: String) -> some View { HStack(spacing: 12) { Symbol(name: i, size: 18).frame(width: 40, height: 40).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 10)); VStack(alignment: .leading, spacing: 2) { Text(n).font(.system(size: 16, weight: .semibold)); Text(d).font(.system(size: 12)).foregroundStyle(ink("on_surface_variant")) } } }
    private func head(_ t: String) -> some View { Text(t).font(.system(size: 11, weight: .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.top, 12).padding(.bottom, 4).padding(.leading, 8) }
    private func item(_ id: String, _ a: (name: String, icon: String), _ pick: String) -> some View {
        Button { m.widget = id } label: { HStack(spacing: 9) { Symbol(name: a.icon, size: 12).frame(width: 18); Text(a.name).lineLimit(1); Spacer(minLength: 0) }.padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle()) }.buttonStyle(.plain).background(ink(id == pick ? "on_surface/0.1" : "none"), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: Colours
final class Thumbs: ObservableObject {
    @Published var images: [URL: NSImage] = [:]; private var asked: Set<URL> = []; private let queue = DispatchQueue(label: "thumbs", qos: .utility)
    func want(_ u: URL) {
        guard asked.insert(u).inserted else { return }
        queue.async {
            guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 340] as CFDictionary) else { return }
            DispatchQueue.main.async { self.images[u] = NSImage(cgImage: i, size: NSSize(width: i.width / 2, height: i.height / 2)) }
        }
    }
}
struct ColorsPage: View {
    @ObservedObject var m: SettingsModel; @StateObject private var thumbs = Thumbs()
    private func full(_ p: String) -> URL { URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }
    var body: some View {
        let source = m.config.str("theme", "source"), modes = m.config.root.get(["wallpaper", "modes"]) as? [Any] ?? []
        Card(title: "Colours from") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(["wallpaper"] + m.names("palettes", "json"), id: \.self) { n in
                    let on = source == n, t = Theme(config: m.config, file: n == "wallpaper" ? full(m.config.str("theme", "colors")) : m.found("palettes/\(n).json"))
                    Button { m.use(palette: n) } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 5) { ForEach(["primary", "tertiary", "on_surface", "surface_container_high", "error"], id: \.self) { Circle().fill(Color(nsColor: t.color($0))).frame(width: 17, height: 17) }; Spacer(minLength: 0) }.padding(10).background(Color(nsColor: t.color("surface")), in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1))
                            Text(n == "wallpaper" ? "Your wallpaper" : n.replacingOccurrences(of: "-", with: " ").capitalized).font(.system(size: 12, weight: on ? .semibold : .regular))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(14)
            HStack(spacing: 10) { Button("Import a palette…") { m.choosePalette() }; Text("Reads palettes made for dbar or Noctalia.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")) }.padding([.horizontal, .bottom], 14)
        }
        Card { SettingRow(m: m, s: SettingsList.of("theme").first { $0.key == "mode" }!, t: .theme)
            ForEach(Array(modes.enumerated()), id: \.offset) { _, x in
                if let x = x as? Table, let n = x["name"] as? String, let f = x["file"] as? String {
                    let on = FileManager.default.fileExists(atPath: full(f).path)
                    HStack { Text(n); Spacer(); Switch(on: on) { m.shell(x[on ? "off" : "on"] as? String ?? "", "", on ? "Turning it off…" : "Turning it on…") } }.padding(.leading, 14).padding(.trailing, 48).padding(.vertical, 10)
                }
            }
        }
        let folder = full(m.config.str("wallpaper", "folder")), files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { ["jpg", "jpeg", "png", "heic", "avif", "webp", "tiff"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let now = NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        Card(title: "Wallpapers") {
            if let u = m.picked {
                HStack(spacing: 16) {
                    ink("on_surface/0.08").frame(width: 190, height: 112).overlay { if let i = thumbs.images[u] { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill) } }.clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 9) {
                        Text(u.deletingPathExtension().lastPathComponent).fontWeight(.semibold).lineLimit(1)
                        if let d = m.pickedColours {
                            let t = Theme(config: m.config, data: d)
                            HStack(spacing: 6) { ForEach(["surface", "surface_container_high", "outline_variant", "primary", "tertiary", "on_surface"], id: \.self) { Circle().fill(Color(nsColor: t.color($0))).frame(width: 24, height: 24).overlay(Circle().strokeBorder(ink("on_surface/0.15"))) } }
                        } else { Text("Reading its colours…").foregroundStyle(ink("on_surface_variant")) }
                        HStack { Button("Use this wallpaper") { m.apply(wallpaper: u) }.disabled(m.working != nil); Button("Cancel") { m.picked = nil } }
                        ForEach(Array(modes.enumerated()), id: \.offset) { _, x in if let x = x as? Table, let n = x["name"] as? String, let f = x["file"] as? String, FileManager.default.fileExists(atPath: full(f).path) { Text("\(n) is on, so these colours stay hidden until you turn it off.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true) } }
                    }
                    Spacer(minLength: 0)
                }.padding(14)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(files, id: \.self) { u in
                    Button { m.pick(u) } label: {
                        ink("on_surface/0.08").frame(height: 92).overlay { if let i = thumbs.images[u] { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill) } }.clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ink(m.picked == u ? "tertiary" : now?.lastPathComponent == u.lastPathComponent ? "primary" : "none"), lineWidth: 3)).contentShape(Rectangle())
                    }.buttonStyle(.plain).onAppear { thumbs.want(u) }.help(u.lastPathComponent)
                }
            }.padding(14)
            if files.isEmpty { Text("There are no pictures in \(folder.path).").foregroundStyle(ink("on_surface_variant")).padding([.horizontal, .bottom], 16) }
        }
        let apps = m.themedApps, shared = m.sharedApp
        if !apps.isEmpty { Card(title: "Apps that follow your wallpaper") {
            Flow(spacing: 7) { ForEach(apps) { a in
                Button { m.follow(a.name, !a.on) } label: { HStack(spacing: 6) { Symbol(name: a.on ? "checkmark" : "plus", size: 9); Text(a.name) }.font(.system(size: 12, weight: a.on ? .medium : .regular)).padding(.horizontal, 11).padding(.vertical, 6).contentShape(Capsule()) }.buttonStyle(.plain)
                    .foregroundStyle(ink(a.on ? "on_primary" : "on_surface_variant")).background(ink(a.on ? "primary" : "none"), in: Capsule()).overlay(Capsule().strokeBorder(ink(a.on ? "none" : "outline_variant")))
                    .help(a.on ? "Stop following the wallpaper" : "Follow the wallpaper again")
            } }.padding(14).disabled(m.working != nil)
            Text("Click to switch an app off or on. An app that is off keeps the colours it has now." + (shared.map { " \($0)’s desktop app always follows, because the bar uses the same colours." } ?? "")).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true).padding([.horizontal, .bottom], 16)
        } }
        Card(title: "How wallpapers are applied") { ForEach(SettingsList.of("wallpaper").filter { !$0.hidden }, id: \.key) { SettingRow(m: m, s: $0, t: .wallpaper) }; SettingRow(m: m, s: SettingsList.of("theme").first { $0.key == "colors" }!, t: .theme) }
    }
}

// MARK: Extensions
struct ExtensionsPage: View {
    @ObservedObject var m: SettingsModel; @State private var asking: Extension?
    var body: some View {
        let mine = Extension.list(m.dir.appendingPathComponent("extensions")), have = Set(mine.map(\.id)), more = Extension.list(m.store.appendingPathComponent("extensions")).filter { !have.contains($0.id) }
        Card(title: "Installed") {
            ForEach(mine) { e in
                line(e) {
                    if !e.settings.isEmpty { Button("Options") { m.widget = "widget." + e.id; m.page = "widgets" } }
                    Button("Remove") { m.remove(e) }
                    Switch(on: m.config.widgets.contains(e.id)) { m.move("w:" + e.id, to: m.config.widgets.contains(e.id) ? .out : .end("right")) }
                }
            }
            if mine.isEmpty { Text("Nothing yet. Add one from below.").foregroundStyle(ink("on_surface_variant")).padding(16) }
        }
        if !more.isEmpty { Card(title: "Available") { ForEach(more) { e in line(e) { Button("Install…") { asking = e } } } } }
        if Raymarch.installed {
            let on = Raymarch.connected(m.store)
            Card(title: "Works with") {
                HStack(spacing: 12) {
                    Symbol(name: "command", size: 16).frame(width: 38, height: 38).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("raymarch").fontWeight(.semibold)
                        Text("Adds bar commands to the launcher: settings, position, look, colours, hide, control center. Any widget can open raymarch when clicked.").font(.system(size: 12)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(); Switch(on: on) { m.raymarch(!on) }
                }.padding(14)
            }
        }
        Card(title: "Make your own") {
            VStack(alignment: .leading, spacing: 8) {
                Text("An extension is a folder with two files: extension.toml says what it is, and main.lua says what it does. Its options appear here by themselves.").fixedSize(horizontal: false, vertical: true)
                HStack { Button("Start a new one") { create() }; Button("Open the folder") { try? FileManager.default.createDirectory(at: m.dir.appendingPathComponent("extensions"), withIntermediateDirectories: true); NSWorkspace.shared.open(m.dir.appendingPathComponent("extensions")) } }
            }.padding(16)
        }
        .sheet(item: $asking) { e in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) { Symbol(name: e.icon, size: 20).frame(width: 44, height: 44).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 11)); VStack(alignment: .leading) { Text("Install \(e.name)?").font(.system(size: 16, weight: .semibold)); Text("Version \(e.version), by \(e.author)").foregroundStyle(ink("on_surface_variant")) } }
                if e.permissions.isEmpty { Label("It asks for nothing. It can only show things in the bar.", systemImage: "checkmark.shield") } else { Text("It asks to:"); ForEach(e.permissions, id: \.self) { Label(Extension.explain($0), systemImage: ["network": "globe", "commands": "terminal", "files": "folder"][$0] ?? "questionmark") } }
                Text("macOS blocks anything it did not ask for.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
                HStack { Spacer(); Button("Cancel") { asking = nil }.keyboardShortcut(.cancelAction); Button("Install") { m.install(e); m.move("w:" + e.id, to: .end("right")); asking = nil }.keyboardShortcut(.defaultAction) }
            }.padding(22).frame(width: 400).foregroundStyle(ink("on_surface")).background(ink("surface"))
        }
    }
    private func line<C: View>(_ e: Extension, @ViewBuilder _ end: () -> C) -> some View {
        HStack(spacing: 12) {
            Symbol(name: e.icon, size: 16).frame(width: 38, height: 38).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(e.name).fontWeight(.semibold); Text(e.about).font(.system(size: 12)).foregroundStyle(ink("on_surface_variant"))
                Text(e.permissions.isEmpty ? "Asks for nothing" : e.permissions.map(Extension.explain).joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(ink("on_surface/0.5"))
            }
            Spacer(); end()
        }.padding(14)
    }
    private func create() {
        var n = 1; while FileManager.default.fileExists(atPath: m.dir.appendingPathComponent("extensions/my-widget-\(n)").path) { n += 1 }
        let d = m.dir.appendingPathComponent("extensions/my-widget-\(n)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try? "name = \"My widget \(n)\"\nversion = \"0.1.0\"\nauthor = \"you\"\ndescription = \"What it shows.\"\nicon = \"sparkles\"\npermissions = []            # network, commands, files\n\n[[setting]]\nkey = \"greeting\"\nname = \"Greeting\"\ntype = \"text\"                # text, number, switch, choice, color\ndefault = \"Hello\"\n".write(to: d.appendingPathComponent("extension.toml"), atomically: true, encoding: .utf8)
        try? "-- Runs once at the start, then every 60 seconds.\ndbar.every(60, function()\n  dbar.show {\n    icon = \"sparkles\",\n    text = dbar.settings.greeting,\n    panel = {\n      { type = \"text\", text = \"The time\", detail = os.date(\"%H:%M\") },\n      { type = \"button\", text = \"Say hi\", action = \"send.hi\" },\n    },\n  }\nend)\n\ndbar.on(\"hi\", function() dbar.show { icon = \"hand.wave.fill\", text = \"Hi!\" } end)\n".write(to: d.appendingPathComponent("main.lua"), atomically: true, encoding: .utf8)
        m.redraw(); m.move("w:my-widget-\(n)", to: .end("right")); NSWorkspace.shared.open(d)
    }
}
