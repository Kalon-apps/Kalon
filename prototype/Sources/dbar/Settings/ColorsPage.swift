import SwiftUI

struct ColorsPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        PaletteCard(m: m)
        Card {
            row("mode")
            ForEach(m.colorModes) { mode in
                HStack {
                    Text(mode.name)
                    Spacer()
                    Switch(on: mode.isOn) { m.shell(mode.isOn ? mode.off : mode.on, "", mode.isOn ? "Turning it off…" : "Turning it on…") }
                }.padding(.leading, 14).padding(.trailing, 48).padding(.vertical, 10)
            }
        }
        if ["wallpaper", ""].contains(m.config.str("theme", "source")), !m.mix.names.isEmpty { MixCard(m: m, previews: m.previews) }
        WallpaperCard(m: m, previews: m.previews)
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
        let starred = m.favorites(.theme)
        let all = m.names("palettes", "json")
        let names = all.filter(starred.contains) + all.filter { !starred.contains($0) }
        Card(title: "Colours from") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                PaletteTile(
                    name: "Your wallpaper", config: m.config,
                    file: m.mix.usesTool ? HomeFolder.full(m.config.str("theme", "colors")) : WallpaperColors.file, on: ["wallpaper", ""].contains(source)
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
                HStack(spacing: 0) { ForEach([false, true], id: \.self) { half(Theme(config: config, file: file, data: data, dark: $0)) } }
                    .frame(height: 70).clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1))
                Text(name).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
            .overlay(alignment: .topTrailing) { if let star, star.on || over { Star(on: star.on, press: star.press) } }.onHover { over = $0 }
    }
    private func half(_ theme: Theme) -> some View {
        func color(_ role: String) -> Color { Color(nsColor: theme.color(role)) }
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 3) {
                Capsule().fill(color("primary")).frame(width: 13, height: 5)
                ForEach(0..<2, id: \.self) { _ in Circle().fill(color("on_surface_variant")).frame(width: 5, height: 5) }
                Spacer(minLength: 0)
            }.padding(.horizontal, 7).frame(height: 13).background(color("surface_container_high"))
            Text("Aa").font(.system(size: 13, weight: .semibold)).foregroundStyle(color("on_surface")).padding(.horizontal, 8)
            HStack(spacing: 4) { ForEach(["primary", "secondary", "tertiary", "error"], id: \.self) { Circle().fill(color($0)).frame(width: 9, height: 9) } }
                .padding(.horizontal, 8)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, alignment: .leading).background(color("surface"))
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
            ScrollView {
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
/// A star on a picture: always there on a favourite, on others while the pointer is over them.
private struct Starred: ViewModifier {
    let on: Bool, press: () -> Void
    @State private var over = false
    func body(content: Content) -> some View { content.overlay(alignment: .topTrailing) { if on || over { Star(on: on, press: press) } }.onHover { over = $0 } }
}
/// The ways to colour the wallpaper that is there, or the one being looked at.
private struct MixCard: View {
    @ObservedObject var m: SettingsModel
    @ObservedObject var previews: MixPreviews
    var body: some View {
        let mix = m.mix
        let picture = m.picked ?? ThemeJob.wallpaper
        let now = m.pickedStyle ?? mix.style(picture)
        Card(title: m.picked == nil ? "Colour mode" : "Colour mode for \(m.picked!.deletingPathExtension().lastPathComponent)") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                ForEach(mix.names, id: \.self) { name in
                    if let data = previews.colors[name] {
                        PaletteTile(name: ColorMix.title(name), config: m.config, data: data, on: name == now) { m.choose(style: name) }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            RoundedRectangle(cornerRadius: 9).fill(ink("on_surface/0.06")).frame(height: 70)
                            Text(ColorMix.title(name)).font(.system(size: 12)).foregroundStyle(ink("on_surface_variant"))
                        }
                    }
                }
            }.padding(14).disabled(m.working != nil)
            if m.picked == nil, let picture {
                HStack {
                    Text("Only for this wallpaper")
                    Spacer()
                    Switch(on: mix.own(picture) != nil, label: "Only for this wallpaper") {
                        m.keep(mix.own(picture) == nil ? mix.general : nil, for: picture)
                        m.colorAgain()
                    }
                }.padding(.horizontal, 16).padding(.bottom, 14)
            }
        }.onChange(of: picture, initial: true) { previews.show(picture, m.config) }
            .onChange(of: mix.names) { previews.show(picture, m.config) }
    }
}
private struct WallpaperCard: View {
    @ObservedObject var m: SettingsModel
    @ObservedObject var previews: MixPreviews
    @StateObject private var thumbs = Thumbs()
    private static let kinds = ["jpg", "jpeg", "png", "heic", "avif", "webp", "tiff"]
    var body: some View {
        let folder = HomeFolder.full(m.config.str("wallpaper", "folder"))
        let starred = m.favorites(.wallpaper)
        let found = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter {
            Self.kinds.contains($0.pathExtension.lowercased())
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let files = found.filter { starred.contains($0.lastPathComponent) } + found.filter { !starred.contains($0.lastPathComponent) }
        let now = ThemeJob.wallpaper?.lastPathComponent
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
                                    ink(m.picked == url ? "tertiary" : now == url.lastPathComponent ? "primary" : "none"), lineWidth: 3)
                            ).contentShape(Rectangle())
                    }.buttonStyle(.plain).onAppear { thumbs.want(url) }.help(url.lastPathComponent)
                        .modifier(Starred(on: starred.contains(url.lastPathComponent)) { m.star(.wallpaper, url.lastPathComponent) })
                }
            }.padding(14)
            if files.isEmpty {
                Text("There are no pictures in \(folder.path).").foregroundStyle(ink("on_surface_variant")).padding([.horizontal, .bottom], 16)
            }
        }.onAppear { thumbs.keepOnly(files) }
    }
    private func picture(_ url: URL) -> some View {
        ink("on_surface/0.08").overlay { if let image = thumbs.images[url] { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) } }
    }
    private func picked(_ url: URL) -> some View {
        HStack(spacing: 16) {
            picture(url).frame(width: 190, height: 112).clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 9) {
                Text(url.deletingPathExtension().lastPathComponent).fontWeight(.semibold).lineLimit(1)
                if let data = previews.colors[m.pickedStyle ?? m.mix.style(url)] {
                    let theme = Theme(config: m.config, data: data)
                    HStack(spacing: 6) {
                        ForEach(["surface", "surface_container_high", "outline_variant", "primary", "tertiary", "on_surface"], id: \.self) {
                            Circle().fill(Color(nsColor: theme.color($0))).frame(width: 24, height: 24).overlay(Circle().strokeBorder(ink("on_surface/0.15")))
                        }
                    }
                } else if !m.mix.names.isEmpty {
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
