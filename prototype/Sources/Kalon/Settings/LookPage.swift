import SwiftUI

struct LookPage: View {
    @ObservedObject var m: SettingsModel
    @AppStorage("everything") private var everything = false
    var body: some View {
        Card(title: "Start from") {
            Tiles(columns: 3) {
                ForEach(m.names("looks", "toml"), id: \.self) { n in
                    let on = m.config.str("bar", "look") == n
                    Button {
                        m.use(look: n)
                    } label: {
                        VStack(spacing: 7) {
                            LookPreview(m: m, name: n).overlay(
                                RoundedRectangle(cornerRadius: 9).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1))
                            Text(n.capitalized).font(.system(size: 12, weight: on ? .semibold : .regular))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(14)
        }
        if everything {
            Segments(options: ["bar", "text and boxes", "panels"], value: m.lookPart) { m.lookPart = $0 }
            switch m.lookPart {
            case "panels": SettingCards(m: m, list: SettingsList.of("panel"), t: .panel)
            case "text and boxes": SettingCards(m: m, list: SettingsList.of("style"), t: .style)
            default: bar { SettingCards(m: m, list: $0, t: $1, folds: $2) }
            }
        } else {
            bar { list, target, _ in Card { line(list, target) } }
            Card { line(SettingsList.of("style"), .style) }
            EverythingButton(more: (SettingsList.look + SettingsList.of("style") + SettingsList.of("panel")).filter { !$0.hidden && $0.advanced }.count)
        }
    }
    /// The settings of the bar. With several there is a row to pick one, and what is about all of them stands below.
    @ViewBuilder private func bar<C: View>(@ViewBuilder _ cards: (_ list: [Setting], _ target: Target, _ last: Bool) -> C) -> some View {
        if m.hasSeveralBars {
            let one = Set(SettingsList.looksOfOne.map(\.key))
            BarRow(m: m)
            if m.picked != Config.main {
                Text("Faded values come from the main bar.").font(.system(size: 12)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4)
            }
            cards(SettingsList.looksOfOne, m.bar, false)
            Text("All bars").font(.system(size: 14, weight: .semibold))
            cards(SettingsList.look.filter { !one.contains($0.key) }, .bar, true)
        } else {
            cards(SettingsList.look, .bar, true)
        }
    }
    /// Only the settings most people touch, and those changed already.
    private func line(_ list: [Setting], _ target: Target) -> some View {
        SettingRows(m: m, list: list.filter { !$0.hidden && (!$0.advanced || m.own(target, $0.key) != nil) }, t: target)
    }
}
/// A small drawing of a look, from its real settings and your real colours.
struct LookPreview: View {
    @ObservedObject var m: SettingsModel
    let name: String
    var body: some View {
        let c = Self.settings(m.found("looks/\(name).toml"))
        let n = { (t: String, k: String) in CGFloat(c.get([t, k]) as? Double ?? 0) }
        let s = { (t: String, k: String) in c.get([t, k]) as? String ?? "none" }
        let h = n("bar", "thickness") * 0.62
        let pill = h - n("style", "inset") * 1.24 - 1
        RoundedRectangle(cornerRadius: 9).fill(
            LinearGradient(colors: [ink("primary/0.35"), ink("tertiary/0.22")], startPoint: .topLeading, endPoint: .bottomTrailing)
        ).frame(height: 74).overlay(alignment: .top) {
            HStack(spacing: max(3, n("bar", "gap") * 0.6)) {
                block(3, pill, s, n, accent: c.get(["widget", "workspaces", "focused", "background"]) as? String ?? "primary")
                block(2, pill, s, n)
                Spacer()
                block(2, pill, s, n)
                block(1, pill, s, n)
            }.padding(.horizontal, 7).frame(height: h).background(ink(s("bar", "background")), in: RoundedRectangle(cornerRadius: n("bar", "radius") * 0.62))
                .overlay(RoundedRectangle(cornerRadius: n("bar", "radius") * 0.62).strokeBorder(ink(s("bar", "border")))).padding(
                    .top, n("bar", "margin") * 0.8
                ).padding(.horizontal, n("bar", "margin_ends") * 0.6)
        }.clipShape(RoundedRectangle(cornerRadius: 9))
    }
    /// Read once for each version of the file, because the page draws itself again for every change.
    private static var known: [URL: (changed: Date?, settings: Table)] = [:]
    private static func settings(_ file: URL) -> Table {
        let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        if let last = known[file], last.changed == changed { return last.settings }
        let own = (try? Toml.parse((try? String(contentsOf: file, encoding: .utf8)) ?? "")) ?? [:]
        let all = own.merged(over: SettingsList.defaults)
        known[file] = (changed, all)
        return all
    }
    private func block(_ k: Int, _ h: CGFloat, _ s: (String, String) -> String, _ n: (String, String) -> CGFloat, accent: String? = nil) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<k, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(ink(i == 1 && accent != nil ? (accent == "none" ? "primary" : accent!) : "on_surface/0.55")).frame(
                    width: i == 1 && accent != nil ? 9 : 7, height: i == 1 && accent != nil ? 9 : 5)
            }
        }
        .padding(.horizontal, 7).frame(height: h).background(
            ink(s("style", "background")), in: RoundedRectangle(cornerRadius: min(h / 2 - 0.5, n("style", "radius") * 0.62))
        ).overlay(RoundedRectangle(cornerRadius: min(h / 2 - 0.5, n("style", "radius") * 0.62)).strokeBorder(ink(s("style", "border"))))
    }
}
