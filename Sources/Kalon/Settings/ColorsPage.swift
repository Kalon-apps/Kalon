import SwiftUI

struct ColorsPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        Segments(options: ["colours", "wallpaper", "picker"], value: m.colorsPart) { m.colorsPart = $0 }
        switch m.colorsPart {
        case "wallpaper": wallpaper
        case "picker": picker
        default: colours
        }
    }
    @ViewBuilder private var colours: some View {
        PaletteCard(m: m)
        Card {
            SettingRows(m: m, list: SettingsList.of("theme").filter { !$0.hidden && $0.section.isEmpty }, t: .theme)
        }
        if ["wallpaper", ""].contains(m.config.str("theme", "source")), !m.mix.names.isEmpty { MixCard(m: m, previews: m.previews) }
        SettingGroups(m: m, groups: m.groups(SettingsList.of("theme").filter { !$0.section.isEmpty }, .theme), opens: 0)
    }
    /// The pictures come last, because there can be hundreds.
    @ViewBuilder private var wallpaper: some View {
        SettingGroups(m: m, groups: m.groups(SettingsList.of("wallpaper"), .wallpaper), title: "Your wallpaper")
        WallpaperCard(m: m)
    }
    @ViewBuilder private var picker: some View {
        Text("The picker shows your wallpapers to choose from, over the whole screen or as a card in the middle of it.").font(.system(size: 12)).foregroundStyle(
            ink("on_surface_variant")
        ).padding(.leading, 4)
        SettingGroups(m: m, groups: m.groups(SettingsList.of("picker"), .picker), title: "Wallpaper picker")
    }
}

// MARK: palettes
private struct PaletteCard: View {
    @ObservedObject var m: SettingsModel
    @State private var browsing = false
    var body: some View {
        let source = m.config.str("theme", "source")
        let starred = m.favorites(.theme)
        let all = m.names("palettes", "json")
        let names = all.filter(starred.contains) + all.filter { !starred.contains($0) }
        Card(title: "Colours from") {
            Tiles(columns: 4) {
                PaletteTile(
                    name: "Your wallpaper", config: m.config,
                    file: Theme.wallpaperFile(m.config), on: ["wallpaper", ""].contains(source)
                ) { m.use(palette: "wallpaper") }
                ForEach(names, id: \.self) { name in
                    PaletteTile(
                        name: name.replacingOccurrences(of: "-", with: " ").capitalized, config: m.config, file: m.found("palettes/\(name).json"),
                        on: source == name,
                        star: (starred.contains(name), { m.star(.theme, name) })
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
/// A palette on both sides, light and dark, each as a small piece of a screen.
struct PaletteTile: View {
    let name: String, config: Config
    var file: URL?, data: Data?
    let on: Bool
    var star: (on: Bool, press: () -> Void)?
    let choose: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 6) {
                PaletteDrawing(swatch: Swatch.of(config, file: file, data: data)).equatable().frame(height: 70)
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1))
                Text(name).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
            .overlay(alignment: .topTrailing) { if let star, star.on || over { Star(on: star.on, press: star.press) } }.onHover { over = $0 }
    }
}
/// The colours of one palette, worked out once for each version of its file. A page shows twenty, and draws them again and again.
final class Swatch {
    let sides: [Theme]
    private init(_ config: Config, _ file: URL?, _ data: Data?) { sides = [false, true].map { Theme(config: config, file: file, data: data, dark: $0) } }

    private struct Key: Hashable { let path: String?, changed: timespec?, data: Data? }
    private static var known: [Key: Swatch] = [:]
    static func of(_ config: Config, file: URL?, data: Data?) -> Swatch {
        let key = Key(path: file?.path, changed: file.flatMap(changed), data: data)
        if let swatch = known[key] { return swatch }
        if known.count > 300 { known = [:] }
        let new = Swatch(config, file, data)
        known[key] = new
        return new
    }
    private static func changed(_ file: URL) -> timespec? {
        var facts = stat()
        return stat(file.path, &facts) == 0 ? facts.st_mtimespec : nil
    }
}
extension timespec: @retroactive Hashable {
    public static func == (a: timespec, b: timespec) -> Bool { a.tv_sec == b.tv_sec && a.tv_nsec == b.tv_nsec }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(tv_sec)
        hasher.combine(tv_nsec)
    }
}
/// One drawing instead of twenty shapes, so that a page full of them scrolls without effort.
private struct PaletteDrawing: View, Equatable {
    let swatch: Swatch
    static func == (a: Self, b: Self) -> Bool { a.swatch === b.swatch }
    var body: some View {
        Canvas { page, size in
            page.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 9))
            for (index, theme) in swatch.sides.enumerated() {
                let left = size.width / 2 * CGFloat(index)
                let wide = size.width / 2
                func fill(_ path: Path, _ role: String) { page.fill(path, with: .color(Color(nsColor: theme.color(role)))) }
                func dot(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat, _ role: String) {
                    fill(Path(ellipseIn: CGRect(x: left + x, y: y, width: side, height: side)), role)
                }
                fill(Path(CGRect(x: left, y: 0, width: wide, height: size.height)), "surface")
                fill(Path(CGRect(x: left, y: 0, width: wide, height: 13)), "surface_container_high")
                fill(Path(roundedRect: CGRect(x: left + 7, y: 4, width: 13, height: 5), cornerRadius: 2.5), "primary")
                for place in 0..<2 { dot(23 + CGFloat(place) * 8, 4, 5, "on_surface_variant") }
                page.draw(
                    Text("Aa").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(nsColor: theme.color("on_surface"))),
                    at: CGPoint(x: left + 8, y: 20), anchor: .topLeading)
                // Closer together where there is little room.
                let step = min(13, (wide - 16 - 9) / 3)
                for (place, role) in ["primary", "secondary", "tertiary", "error"].enumerated() { dot(8 + CGFloat(place) * step, 43, 9, role) }
            }
        }
    }
}
/// Puts something among the favourites, which come first.
struct Star: View {
    let on: Bool, press: () -> Void
    var body: some View {
        Button(action: press) {
            Symbol(name: on ? "star.fill" : "star", size: 10).foregroundStyle(ink(on ? "primary" : "on_surface")).frame(width: 22, height: 22).background(
                ink("surface/0.85"), in: Circle()
            ).contentShape(Circle())
        }.buttonStyle(.plain).padding(4).help(on ? "Remove from the favourites" : "Add to the favourites").accessibilityLabel(
            on ? "Favourite" : "Not a favourite")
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
            Scroller {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(shown) { entry in
                        PaletteTile(name: fetching == entry.name ? "Getting it…" : entry.name, config: m.config, data: entry.colors, on: false) {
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
/// The ways to colour the wallpaper that is there.
private struct MixCard: View {
    @ObservedObject var m: SettingsModel
    @ObservedObject var previews: MixPreviews
    var body: some View {
        let mix = m.mix
        let picture = ThemeJob.wallpaper
        let now = mix.style(picture)
        Card(title: "Colour mode") {
            Tiles(columns: 5) {
                ForEach(mix.names, id: \.self) { name in
                    if let data = previews.colors[name] {
                        PaletteTile(name: name.capitalized, config: m.config, data: data, on: name == now) { m.choose(style: name) }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            RoundedRectangle(cornerRadius: 9).fill(ink("on_surface/0.06")).frame(height: 70)
                            Text(name.capitalized).font(.system(size: 12)).foregroundStyle(ink("on_surface_variant"))
                        }
                    }
                }
            }.padding(14).disabled(m.working != nil)
            if let picture {
                HStack {
                    Text("Only for this wallpaper")
                    Spacer()
                    Switch(on: mix.own(picture) != nil, label: "Only for this wallpaper") {
                        m.keep(mix.own(picture) == nil ? mix.general : nil, for: picture)
                    }
                }.padding(.horizontal, 14).padding(.bottom, 14)
            }
        }.onChange(of: picture, initial: true) { previews.show(picture) }
    }
}
extension SettingsModel {
    /// The folder Kalon takes pictures from now: light and dark may each have their own.
    static func picturesFolder(_ config: Config) -> URL { Wallpapers(config).folder(isDark: Theme.isDark(config)) }
}
private struct WallpaperCard: View {
    @ObservedObject var m: SettingsModel
    @StateObject private var thumbs = Thumbs()
    var body: some View {
        let folder = SettingsModel.picturesFolder(m.config)
        let starred = m.favorites(.wallpaper)
        let files = Wallpapers.favoritesFirst(Wallpapers.pictures(in: folder), starred)
        let now = ThemeJob.wallpaper?.lastPathComponent
        Card(title: "Your pictures") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(files, id: \.self) { url in
                    let name = url.lastPathComponent
                    Button {
                        m.use(wallpaper: url)
                    } label: {
                        WallpaperTile(url: url, thumbs: thumbs, on: now == name)
                    }.buttonStyle(Pressed()).help(name).accessibilityLabel(name)
                        .overlay(alignment: .topTrailing) { Star(on: starred.contains(name)) { m.star(.wallpaper, name) } }
                }
            }.padding(14).animation(Animation(.fade), value: starred)
            if files.isEmpty {
                Text("There are no pictures in \(folder.path).").foregroundStyle(ink("on_surface_variant")).padding([.horizontal, .bottom], 16)
            }
        }.onAppear { thumbs.keepOnly(files) }
    }
}
private struct WallpaperTile: View {
    let url: URL, thumbs: Thumbs, on: Bool
    @State private var image: CGImage?
    @State private var over = false
    var body: some View {
        ink("on_surface/0.08").overlay {
            if let image = image ?? thumbs.images[url] { Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill) }
        }.frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ink(on ? "primary" : over ? "primary/0.5" : "none"), lineWidth: 3)).contentShape(
                Rectangle()
            )
            .onHover { over = $0 }
            .onAppear { thumbs.want(url) { image = $0 } }
    }
}
