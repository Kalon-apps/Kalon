import SwiftUI

/// An app that can wear the colours.
struct ColoredApp: Identifiable, Equatable {
    enum State: Equatable {
        case off, good
        /// On, but the app does not have today's colours. Says why.
        case behind(String)
        /// On, and another theme is chosen in the app by the person. Says what to choose and where, nothing is wrong.
        case yours(String)
    }
    static func state(_ fit: AppThemes.Fit?, tip: String?, trouble: String?) -> State {
        switch fit {
        case .good: .good
        // An app with a step to do by hand keeps the person's choice: the page says the step, and nothing to try again.
        case .elsewhere: tip.map(State.yours) ?? .behind("Its own settings choose another theme now")
        default: .behind(trouble ?? "It does not have today’s colours yet")
        }
    }
    let id: String, name: String, state: State, colors: [String]
    /// What is left to do by hand, once.
    var tip: String?
    /// Where its format is, when somebody added it.
    var folder: URL?

    /// The colours a file uses most, in the order they first appear.
    static func colors(_ texts: [String]) -> [String] {
        var times: [String: Int] = [:]
        var order: [String] = []
        for text in texts {
            for match in text.prefix(60_000).matches(of: #/#[0-9a-fA-F]{6}\b/#) {
                let color = match.output.lowercased()
                if times.updateValue(times[color, default: 0] + 1, forKey: color) == nil { order.append(color) }
            }
        }
        let most = Set(order.enumerated().sorted { (times[$1.element]!, $0.offset) < (times[$0.element]!, $1.offset) }.prefix(6).map(\.element))
        return order.filter(most.contains)
    }
}

/// Looks at the apps' files, away from the main thread.
final class ColoredApps: ObservableObject {
    @Published private(set) var all: [ColoredApp] = []
    /// Looked, and there is no app that can wear the colours.
    @Published private(set) var foundNone = false
    /// What went wrong the last time, by the name of the app.
    var troubles: [String: String] = [:]
    private let queue = DispatchQueue(label: "apps", qos: .userInitiated)

    func look(_ m: SettingsModel) {
        let ours = m.ownThemes.map { (theme: $0, on: m.wears($0)) }
        let template = Template(m.config)
        let troubles = troubles
        queue.async { [weak self] in
            func read(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
            let themes = template.map { AppThemes(all: ours.map(\.theme), template: $0) }
            let found = ours.map { theme, on in
                var state = ColoredApp.State.off
                if on {
                    state = ColoredApp.state(themes?.fit(theme), tip: theme.tip, trouble: troubles[theme.name])
                }
                return ColoredApp(
                    id: theme.id, name: theme.name, state: state, colors: on ? ColoredApp.colors(theme.files.map { read(HomeFolder.full($0.to)) }) : [],
                    tip: on ? theme.tip : nil, folder: theme.added)
            }
            let sorted = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            DispatchQueue.main.async {
                guard let self else { return }
                if self.all != sorted { self.all = sorted }
                if self.foundNone != sorted.isEmpty { self.foundNone = sorted.isEmpty }
            }
        }
    }
}

struct AppsPage: View {
    @ObservedObject var m: SettingsModel
    @StateObject private var apps = ColoredApps()
    var body: some View {
        let on = apps.all.filter { $0.state != .off }
        let behind = on.filter { if case .behind = $0.state { true } else { false } }
        Card {
            HStack(spacing: 10) {
                Symbol(name: behind.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill", size: 18).foregroundStyle(
                    ink(behind.isEmpty ? "primary" : "error"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        on.isEmpty
                            ? "No app follows yet"
                            : behind.isEmpty ? "All \(on.count) apps have today’s colours" : "\(behind.count) of \(on.count) apps are behind"
                    ).fontWeight(.semibold)
                    Text("Switch an app on and it wears the same colours as the bar, whatever they are.").font(.system(size: 11)).foregroundStyle(
                        ink("on_surface_variant"))
                }
                Spacer()
                Button("Colour them all again") { again() }.disabled(m.working != nil || on.isEmpty)
            }.padding(14)
        }
        Card(title: "On this Mac") {
            if apps.foundNone {
                Text("None of the apps Kalon knows is here yet. Once you use one, such as kitty, Zed or Obsidian, it appears in this list.").font(
                    .system(size: 11)
                ).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true).padding(14).frame(
                    maxWidth: .infinity, alignment: .leading)
            }
            ForEach(apps.all) { app in
                if app.id != apps.all.first?.id { Rectangle().fill(ink("on_surface/0.07")).frame(height: 1).padding(.leading, 54) }
                row(app)
            }
        }.disabled(m.working != nil)
        if !m.offered.isEmpty { offer }
        Card(title: "Another app") {
            HStack(spacing: 10) {
                Text("A folder that says which file to write and which colours go in it. Those made for Kalon, Noctalia and matugen work.").font(
                    .system(size: 11)
                ).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 10)
                Button("Add an app…") { choose() }
                Button("Make your own…") { make() }
            }.padding(14)
        }
        Text(
            "An app that is switched off here gets no new colours. What Kalon set in it is put back; a theme you chose in it yourself stays."
        ).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4)
            .onAppear { apps.look(m) }.onReceive(m.objectWillChange.debounce(for: .milliseconds(250), scheduler: RunLoop.main)) { apps.look(m) }
    }
    /// Nothing of somebody else's is written or run before it was shown here.
    private var offer: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(m.offered) { one in
                    HStack(alignment: .top, spacing: 12) {
                        AppPicture(name: one.theme.name).frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Add \(one.theme.name)?").fontWeight(.semibold)
                            ForEach(one.deeds, id: \.self) { small($0) }
                            if !one.theme.present { small("This Mac has nothing at \(one.theme.needs), so the app may not be here.", "error") }
                        }
                    }
                }
                HStack {
                    Button(m.offered.count == 1 ? "Add it" : "Add all \(m.offered.count)") {
                        m.add(m.offered)
                        m.offered = []
                    }
                    Button("Cancel") { m.offered = [] }
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.message = "Choose the folder of an app format, or its .toml file"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { m.offered = try AppFormat.read(url) } catch { m.note = error.localizedDescription }
    }
    private func make() {
        do {
            NSWorkspace.shared.open(try AppFormat.start(in: m.dir))
            m.objectWillChange.send()
        } catch { m.note = error.localizedDescription }
    }
    private func row(_ app: ColoredApp) -> some View {
        HStack(spacing: 12) {
            AppPicture(name: app.name).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).fontWeight(.medium)
                switch app.state {
                case .off: small("Off")
                case .good: small(app.tip.map { "One step for you: \($0)" } ?? "Has today’s colours")
                case .behind(let why): small(why + ".", "error")
                case .yours(let what): small(what)
                }
            }
            Spacer(minLength: 10)
            HStack(spacing: -4) {
                ForEach(app.colors, id: \.self) {
                    Circle().fill(Color(nsColor: Theme.hex($0) ?? .clear)).frame(width: 15, height: 15).overlay(
                        Circle().strokeBorder(ink("on_surface/0.18")))
                }
            }.opacity(app.state == .off ? 0.35 : 1).accessibilityHidden(true)
            if case .behind = app.state { Button("Try again") { again() }.controlSize(.small) }
            if let folder = app.folder {
                Menu {
                    Button("Open its folder") { NSWorkspace.shared.open(folder) }
                    Button("Remove it") { m.remove(app.id, folder) { apps.troubles = $0 } }
                } label: {
                    Symbol(name: "ellipsis", size: 13)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26).accessibilityLabel("More for \(app.name)")
            }
            Switch(on: app.state != .off, label: app.name) { turn(app) }
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }
    private func small(_ text: String, _ color: String = "on_surface_variant") -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(ink(color)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
    private func turn(_ app: ColoredApp) {
        if let theme = m.ownThemes.first(where: { $0.id == app.id }) { m.wear(theme, app.state == .off) { apps.troubles = $0 } }
    }
    private func again() {
        m.colorApps { apps.troubles = $0 }
    }
}

/// An app's own icon. Those that live in a terminal have none.
struct AppPicture: View {
    let name: String
    var body: some View {
        if let app = Self.apps[Self.plain(name)] {
            Image(nsImage: Self.icon(app)).resizable()
        } else {
            Symbol(name: "terminal", size: 14).foregroundStyle(ink("on_surface_variant")).frame(maxWidth: .infinity, maxHeight: .infinity).background(
                ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7))
        }
    }
    private static var icons: [URL: NSImage] = [:]
    private static func icon(_ app: URL) -> NSImage {
        if let icon = icons[app] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        icons[app] = icon
        return icon
    }
    private static func plain(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }
    /// The way the app itself writes its name.
    static func name(_ name: String) -> String { apps[plain(name)]?.deletingPathExtension().lastPathComponent ?? name }
    private static let apps: [String: URL] = {
        let folders = ["/System/Applications", "/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications"].map { URL(fileURLWithPath: $0) }
        let all = folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }.filter {
            $0.pathExtension == "app"
        }
        return Dictionary(all.map { (plain($0.deletingPathExtension().lastPathComponent), $0) }) { $1 }
    }()
}

extension SettingsModel {
    /// The apps on this Mac that Kalon can colour.
    var ownThemes: [AppTheme] { AppTheme.all(dir).filter(\.present) }
    func add(_ formats: [AppFormat]) {
        let template = Template(config)
        do {
            for one in formats { try one.add(to: dir, template) }
            note =
                formats.first { !$0.theme.present }.map { "\($0.theme.name) was added. It shows up here once the app is on this Mac." }
                ?? "Added. Switch it on to colour it."
        } catch { note = error.localizedDescription }
        objectWillChange.send()
    }
    /// It is switched off first, so the app looks the way it did before.
    func remove(_ id: String, _ folder: URL, _ done: @escaping ([String: String]) -> Void) {
        func gone() {
            do { try FileManager.default.trashItem(at: folder, resultingItemURL: nil) } catch { note = error.localizedDescription }
            objectWillChange.send()
        }
        guard worn.contains(id) else { return gone() }
        set(.theme, "apps", worn.filter { $0 != id })
        colorApps {
            done($0)
            gone()
        }
    }
    private var worn: [String] { (config.root.get(["theme", "apps"]) as? [Any] ?? []).compactMap { $0 as? String } }
    func wears(_ app: AppTheme) -> Bool { worn.contains(app.id) }
    func wear(_ app: AppTheme, _ on: Bool, _ done: @escaping ([String: String]) -> Void) {
        func save() {
            set(.theme, "apps", on ? worn + [app.id] : worn.filter { $0 != app.id })
            colorApps(done)
        }
        guard on else { return save() }
        working = "Getting the colours for \(app.name)…"
        app.fetch { [weak self] trouble in
            self?.working = nil
            if let trouble { self?.note = trouble } else { save() }
        }
    }
    /// The bar does this by itself. Doing it here too shows what went wrong, by app, and works while the bar is closed.
    func colorApps(_ done: @escaping ([String: String]) -> Void) {
        guard let program = Bundle.main.executablePath else { return }
        run(program, ["theme", "--config", file.url.path]) { [weak self] output in
            let lines = String(decoding: output, as: UTF8.self).components(separatedBy: "\n").filter { !$0.isEmpty }
            done(
                lines.reduce(into: [:]) { all, line in
                    let parts = line.components(separatedBy: ": ")
                    if parts.count > 1 { all[parts[0]] = parts.dropFirst().joined(separator: ": ") }
                })
            if let first = lines.first { self?.note = first }
            self?.objectWillChange.send()
        }
    }
}
