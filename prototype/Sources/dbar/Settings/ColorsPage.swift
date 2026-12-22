import SwiftUI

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
