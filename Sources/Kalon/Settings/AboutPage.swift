import SwiftUI

/// What Kalon is called, what its picture shows, which one this is and whose work is in it.
struct AboutPage: View {
    /// On a page of ink the picture is printed in ink as well.
    let eink: Bool
    /// Another number when the colours change. Without it SwiftUI sees nothing new here and leaves the old ones.
    let skin: Int

    static let credits = [
        (name: "Lua", by: "Lua.org, PUC-Rio", licence: "MIT"),
        (name: "Palettes and app themes", by: "Noctalia", licence: "MIT"),
        (name: "What is playing", by: "mediaremote-adapter, Jonas van den Berg", licence: "BSD 3-Clause"),
        (name: "Logos of AI usage", by: "LobeHub", licence: "MIT"),
    ]
    static let family = [
        (mark: "galene", name: "Galene", about: "the window manager"), (mark: "thyra", name: "Thyra", about: "the launcher"),
        (mark: "theke", name: "Theke", about: "the file manager"),
    ]
    static let source = URL(string: "https://github.com/Kalon-apps/Kalon")!

    static func version(_ info: [String: Any]) -> String {
        guard let version = info["CFBundleShortVersionString"] as? String else { return "Not packaged" }
        let build = (info["CFBundleVersion"] as? String).map { ", build \($0)" } ?? ""
        return version + build + ((info["KalonCommit"] as? String).map { " (\($0))" } ?? "")
    }

    var body: some View {
        HStack(spacing: 30) {
            if let picture = eink ? OwnPicture.printed : OwnPicture.app {
                Image(nsImage: picture).resizable().interpolation(.high).frame(width: 232, height: 232).padding(-20).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Kalon").font(.system(size: 34, weight: .bold))
                Text("Καλόν, Greek for beautiful, noble and good.").font(.system(size: 15, weight: .medium))
                Text(
                    "A hand holds a mirror so near that the face fills it, and beside it stands ΚΑΛΟΝ, the way the painters of Athenian oil flasks wrote “beautiful” next to people."
                ).foregroundStyle(ink("on_surface_variant")).lineSpacing(3)
                Text("A status bar that takes its colours from your wallpaper.").foregroundStyle(ink("on_surface_variant"))
            }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: 400, alignment: .leading)
        }.padding(.vertical, 12)
        Card {
            line("Version", Self.version(Bundle.main.infoDictionary ?? [:]))
            divider
            HStack {
                Text("Source")
                Spacer(minLength: 16)
                Link("github.com/Kalon-apps/Kalon", destination: Self.source).foregroundStyle(ink("primary"))
            }.padding(.horizontal, 14).padding(.vertical, 10)
        }
        Card(title: "With thanks to") {
            ForEach(Array(Self.credits.enumerated()), id: \.offset) { index, one in
                if index > 0 { divider }
                line(one.name, one.by + " · " + one.licence)
            }
        }
        HStack(spacing: 24) {
            ForEach(Self.family, id: \.mark) { one in
                HStack(spacing: 8) {
                    if let mark = OwnPicture.mark(one.mark) { Image(nsImage: mark).resizable().renderingMode(.template).frame(width: 18, height: 18) }
                    Text("\(one.name), \(one.about)")
                }
            }
        }.font(.system(size: 12)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4).padding(.top, 4)
    }
    private var divider: some View { Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14) }
    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer(minLength: 16)
            Text(value).foregroundStyle(ink("on_surface_variant")).multilineTextAlignment(.trailing).textSelection(.enabled)
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }
}
