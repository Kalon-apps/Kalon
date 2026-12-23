import SwiftUI

/// The control center: a column of pages, and the page in use. "panel.control.sound" opens it on its sound page.
enum ControlPanel: PanelKind {
    static let name = "control", width: CGFloat? = nil
    /// The graphs go on while other pages are open, so they have no gap when somebody comes back.
    static var needs: [Source] { LoadTrail.wanted(Skin.config) ? [SystemSource.shared] : [] }
    static func view(_ request: PanelRequest) -> some View { Center(page: request.page ?? "home") }

    /// What the person chose in [control], with only things that exist.
    struct Choice {
        let pages: [ControlPage], shortcuts: [Shortcut], cards: [HomeCard], sidebar: String, width: CGFloat, labels: Bool
        init(_ config: Config) {
            func list(_ key: String) -> [String] { (config.root.get(["control", key]) as? [Any] ?? []).compactMap { $0 as? String } }
            pages = list("pages").compactMap(ControlPage.find).filter { $0.exists() }
            shortcuts = list("shortcuts").compactMap(Shortcut.find)
            cards = list("cards").compactMap(HomeCard.init)
            sidebar = config.str("control", "sidebar")
            width = config.num("control", "width")
            labels = config.flag("control", "labels")
        }
    }

    private struct Center: View {
        @State var page: String
        private let choice = Choice(Skin.config)
        var body: some View {
            let pages = [ControlPage.home] + choice.pages
            let now = pages.first { $0.id == page } ?? ControlPage.find(page) ?? pages[0]
            HStack(alignment: .top, spacing: 14) {
                if choice.sidebar != "none" { column(pages, now) }
                VStack(alignment: .leading, spacing: 12) {
                    if now.id != "home" { title(now) }
                    now.view(self.choice) { page = $0 }.id(now.id)
                }.frame(width: choice.width, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        private func column(_ pages: [ControlPage], _ now: ControlPage) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(pages) { item in PageButton(page: item, on: item.id == now.id, wide: choice.sidebar == "full") { page = item.id } }
            }
            .padding(5).background(ink("on_surface/0.05"), in: RoundedRectangle(cornerRadius: 14))
        }
        private func title(_ page: ControlPage) -> some View {
            HStack(spacing: 8) {
                if choice.sidebar == "none" { IconButton("chevron.left", "Back") { self.page = "home" } }
                Text(page.title).font(face(17, .bold))
                Spacer()
                if let settings = page.settings { IconButton("arrow.up.forward.app", "Open in System Settings", size: 12) { Actions.perform(settings) } }
            }.frame(minHeight: 32)
        }
    }
    private struct PageButton: View {
        let page: ControlPage, on: Bool, wide: Bool, action: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: action) {
                HStack(spacing: 9) {
                    Symbol(name: page.icon, size: 14).frame(width: 34, height: 32)
                    if wide {
                        Text(page.title).fontWeight(.medium).fixedSize()
                        Spacer(minLength: 12)
                    }
                }.frame(width: wide ? 150 : nil, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(ink(on ? "on_primary" : "on_surface")).background(
                ink(on ? "primary" : over ? "on_surface/0.1" : "none"), in: RoundedRectangle(cornerRadius: 10)
            )
            .onHover { over = $0 }.help(page.title).accessibilityLabel(page.title).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
