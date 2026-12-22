import SwiftUI

struct ColorsPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        PaletteCard(m: m)
        Card {
            row("mode")
            if ThemeJob.makesOwn(m.config) { row("style") }
            ForEach(m.colorModes) { mode in
                HStack {
                    Text(mode.name)
                    Spacer()
                    Switch(on: mode.isOn) { m.shell(mode.isOn ? mode.off : mode.on, "", mode.isOn ? "Turning it off…" : "Turning it on…") }
                }.padding(.leading, 14).padding(.trailing, 48).padding(.vertical, 10)
            }
        }
        WallpaperCard(m: m)
        AppsCard(m: m)
        SettingCards(m: m, list: SettingsList.of("wallpaper"), t: .wallpaper, title: "Your own wallpaper tools")
        SettingCards(m: m, list: SettingsList.of("theme").filter { ["colors", "command"].contains($0.key) }, t: .theme, title: "Your own colours")
    }
    private func row(_ key: String) -> some View { SettingRow(m: m, s: SettingsList.of("theme").first { $0.key == key }!, t: .theme) }
}

/// A switch of the person's own wallpaper tool.
struct ColorMode: Identifiable {
    let name: String, on: String, off: String, file: URL
    var id: String { name }
    var isOn: Bool { FileManager.default.fileExists(atPath: file.path) }
}
extension SettingsModel {
    var colorModes: [ColorMode] {
        (config.root.get(["wallpaper", "modes"]) as? [Any] ?? []).compactMap { $0 as? Table }.compactMap { mode in
            guard let name = mode["name"] as? String, let file = mode["file"] as? String else { return nil }
            return ColorMode(name: name, on: mode["on"] as? String ?? "", off: mode["off"] as? String ?? "", file: HomeFolder.full(file))
        }
    }
}

// MARK: palettes
private struct PaletteCard: View {
    @ObservedObject var m: SettingsModel
    @State private var browsing = false
    var body: some View {
        let source = m.config.str("theme", "source")
        Card(title: "Colours from") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(["wallpaper"] + m.names("palettes", "json"), id: \.self) { name in
                    let file =
                        name == "wallpaper"
                        ? (m.config.str("theme", "colors").isEmpty ? WallpaperColors.file : HomeFolder.full(m.config.str("theme", "colors")))
                        : m.found("palettes/\(name).json")
                    Swatch(
                        name: name == "wallpaper" ? "Your wallpaper" : name.replacingOccurrences(of: "-", with: " ").capitalized,
                        theme: Theme(config: m.config, file: file), on: source == name
                    ) { m.use(palette: name) }
                }
            }.padding(14)
            HStack(spacing: 10) {
                Button(browsing ? "Close the list" : "More palettes…") { browsing.toggle() }
                Button("Import a palette…") { m.choosePalette() }
            }.padding([.horizontal, .bottom], 14)
            if browsing { CommunityList(m: m).padding([.horizontal, .bottom], 14) }
        }
    }
}
private struct Swatch: View {
    let name: String, theme: Theme, on: Bool, choose: () -> Void
    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    ForEach(["primary", "secondary", "tertiary", "on_surface", "error"], id: \.self) {
                        Circle().fill(Color(nsColor: theme.color($0))).frame(width: 14, height: 14)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10).background(Color(nsColor: theme.color("surface")), in: RoundedRectangle(cornerRadius: 9)).overlay(
                    RoundedRectangle(cornerRadius: 9).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1))
                Text(name).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The palettes people made for Noctalia. The list is fetched when it is opened, a palette when it is chosen.
private final class Community: ObservableObject {
    struct Entry: Identifiable {
        let name: String, colors: Data
        var id: String { name }
    }
    @Published var entries: [Entry] = []
    @Published var trouble: String?
    private static let address = URL(string: "https://api.noctalia.dev")!
    func load() {
        guard entries.isEmpty else { return }
        trouble = nil
        URLSession.shared.dataTask(with: Net.request(Self.address.appendingPathComponent("palettes"))) { data, _, error in
            let found = data.map(Self.read) ?? []
            DispatchQueue.main.async {
                self.entries = found
                if found.isEmpty { self.trouble = error?.localizedDescription ?? "The list could not be read." }
            }
        }.resume()
    }
    static func read(_ data: Data) -> [Entry] {
        ((try? JSONSerialization.jsonObject(with: data)) as? [Table] ?? []).compactMap { one in
            guard let name = one["name"] as? String,
                let colors = try? JSONSerialization.data(withJSONObject: ["dark": preview(one["dark"]), "light": preview(one["light"])])
            else { return nil }
            return Entry(name: name, colors: colors)
        }
    }
    /// The list leaves the text colour out, so the preview takes one that can be read.
    private static func preview(_ side: Any?) -> Table {
        var side = side as? Table ?? [:]
        let surface = Palette.hex(side["surface"]) ?? "#000000"
        side["on_surface"] = Palette.contrast(surface, "#ffffff") > Palette.contrast(surface, "#000000") ? "#eeeeee" : "#222222"
        return side
    }
    func fetch(_ name: String, _ done: @escaping (Data?) -> Void) {
        URLSession.shared.dataTask(with: Net.request(Self.address.appendingPathComponent("palette").appendingPathComponent(name))) { data, answer, _ in
            DispatchQueue.main.async { done((answer as? HTTPURLResponse)?.statusCode == 200 ? data : nil) }
        }.resume()
    }
}
private struct CommunityList: View {
    @ObservedObject var m: SettingsModel
    @StateObject private var community = Community()
    @State private var query = ""
    @State private var fetching: String?
    var body: some View {
        let shown = community.entries.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Search \(community.entries.count) palettes", text: $query).textFieldStyle(.plain).padding(.horizontal, 10).frame(
                    width: 240, height: 28
                ).background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 7))
                Spacer()
                Text("Made by the Noctalia community").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
            }
            if let trouble = community.trouble {
                HStack {
                    Text(trouble)
                    Button("Try again") { community.load() }
                }
            } else if community.entries.isEmpty {
                ProgressView().controlSize(.small)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(shown) { entry in
                        Swatch(name: fetching == entry.name ? "Getting it…" : entry.name, theme: Theme(config: m.config, data: entry.colors), on: false) {
                            guard fetching == nil else { return }
                            fetching = entry.name
                            community.fetch(entry.name) { data in
                                fetching = nil
                                if let data { m.add(palette: data, named: entry.name) } else { m.note = "“\(entry.name)” could not be downloaded." }
                            }
                        }
                    }
                }.padding(1)
            }.frame(height: 330)
        }.onAppear { community.load() }
    }
}

// MARK: wallpapers
final class Thumbs: ObservableObject {
    @Published var images: [URL: NSImage] = [:]
    private var asked: Set<URL> = []
    private let queue = DispatchQueue(label: "thumbs", qos: .utility)
    func want(_ url: URL) {
        guard asked.insert(url).inserted else { return }
        queue.async {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(
                    source, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 340,
                    ] as CFDictionary)
            else { return }
            DispatchQueue.main.async { self.images[url] = NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2)) }
        }
    }
}
private struct WallpaperCard: View {
    @ObservedObject var m: SettingsModel
    @StateObject private var thumbs = Thumbs()
    private static let kinds = ["jpg", "jpeg", "png", "heic", "avif", "webp", "tiff"]
    var body: some View {
        let folder = HomeFolder.full(m.config.str("wallpaper", "folder"))
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter {
            Self.kinds.contains($0.pathExtension.lowercased())
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let now = ThemeJob.wallpaper
        Card(title: "Wallpapers") {
            if let url = m.picked { picked(url).padding(14) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(files, id: \.self) { url in
                    Button {
                        m.pick(url)
                    } label: {
                        picture(url).frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8).strokeBorder(
                                    ink(m.picked == url ? "tertiary" : now?.lastPathComponent == url.lastPathComponent ? "primary" : "none"), lineWidth: 3)
                            ).contentShape(Rectangle())
                    }.buttonStyle(.plain).onAppear { thumbs.want(url) }.help(url.lastPathComponent)
                }
            }.padding(14)
            if files.isEmpty {
                Text("There are no pictures in \(folder.path).").foregroundStyle(ink("on_surface_variant")).padding([.horizontal, .bottom], 16)
            }
        }
    }
    private func picture(_ url: URL) -> some View {
        ink("on_surface/0.08").overlay { if let image = thumbs.images[url] { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) } }
    }
    private func picked(_ url: URL) -> some View {
        HStack(spacing: 16) {
            picture(url).frame(width: 190, height: 112).clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 9) {
                Text(url.deletingPathExtension().lastPathComponent).fontWeight(.semibold).lineLimit(1)
                if let data = m.pickedColours {
                    let theme = Theme(config: m.config, data: data)
                    HStack(spacing: 6) {
                        ForEach(["surface", "surface_container_high", "outline_variant", "primary", "tertiary", "on_surface"], id: \.self) {
                            Circle().fill(Color(nsColor: theme.color($0))).frame(width: 24, height: 24).overlay(Circle().strokeBorder(ink("on_surface/0.15")))
                        }
                    }
                } else {
                    Text("Reading its colours…").foregroundStyle(ink("on_surface_variant"))
                }
                HStack {
                    Button("Use this wallpaper") { m.apply(wallpaper: url) }.disabled(m.working != nil)
                    Button("Cancel") { m.picked = nil }
                }
                ForEach(m.colorModes.filter(\.isOn)) {
                    Text("\($0.name) is on, so these colours stay hidden until you turn it off.").font(.system(size: 11)).foregroundStyle(
                        ink("on_surface_variant")
                    ).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: apps
private struct AppsCard: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        let theirs = m.themedApps
        let shared = m.sharedApp
        let ours = m.ownThemes
        if !theirs.isEmpty {
            Card(title: "Apps that follow your wallpaper") {
                Flow(spacing: 7) { ForEach(theirs) { app in AppChip(name: app.name, on: app.on) { m.follow(app.name, !app.on) } } }.padding(14).disabled(
                    m.working != nil)
                small(
                    "Your own wallpaper tool colours these. An app that is off keeps the colours it has now."
                        + (shared.map { " \($0)’s desktop app always follows, because the bar uses the same colours." } ?? ""))
            }
        }
        if !ours.isEmpty {
            Card(title: theirs.isEmpty ? "Apps that wear the same colours" : "More apps that can wear the bar’s colours") {
                Flow(spacing: 7) { ForEach(ours) { app in AppChip(name: app.name, on: m.wears(app)) { m.wear(app, !m.wears(app)) } } }.padding(14).disabled(
                    m.working != nil)
                ForEach(ours.filter { m.wears($0) && $0.tip != nil }) { app in small("\(app.name): \(app.tip!)").textSelection(.enabled) }
                small("Click one to colour it. Click again and it looks the way it did before.")
            }
        }
    }
    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true).padding(
            [.horizontal, .bottom], 14)
    }
}
private struct AppChip: View {
    let name: String, on: Bool, press: () -> Void
    var body: some View {
        Button(action: press) {
            HStack(spacing: 6) {
                Symbol(name: on ? "checkmark" : "plus", size: 9)
                Text(name)
            }.font(.system(size: 12, weight: on ? .medium : .regular)).padding(.horizontal, 11).padding(.vertical, 6).contentShape(Capsule())
        }.buttonStyle(.plain)
            .foregroundStyle(ink(on ? "on_primary" : "on_surface_variant")).background(ink(on ? "primary" : "none"), in: Capsule()).overlay(
                Capsule().strokeBorder(ink(on ? "none" : "outline_variant"))
            ).accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension SettingsModel {
    /// The apps on this Mac that dbar can colour, without those that a tool of the person's own already colours.
    var ownThemes: [AppTheme] {
        func plain(_ name: String) -> String { name.lowercased().filter(\.isLetter) }
        let taken = Set(themedApps.filter(\.on).map { plain($0.name) })
        return AppTheme.all(dir).filter { theme in theme.present && (wears(theme) || !taken.contains { plain(theme.name).hasPrefix($0) }) }
    }
    private var worn: [String] { (config.root.get(["theme", "apps"]) as? [Any] ?? []).compactMap { $0 as? String } }
    func wears(_ app: AppTheme) -> Bool { worn.contains(app.id) }
    func wear(_ app: AppTheme, _ on: Bool) {
        func save() {
            set(.theme, "apps", on ? worn + [app.id] : worn.filter { $0 != app.id })
            colorApps()
        }
        guard on else { return save() }
        working = "Getting the colours for \(app.name)…"
        app.fetch { [weak self] trouble in
            self?.working = nil
            if let trouble { self?.note = trouble } else { save() }
        }
    }
    /// The bar does this by itself. Doing it here too shows what went wrong, and works while the bar is closed.
    private func colorApps() {
        guard let program = Bundle.main.executablePath else { return }
        run(program, ["theme", "--config", file.url.path]) { [weak self] output in
            let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { self?.note = text }
        }
    }
}
