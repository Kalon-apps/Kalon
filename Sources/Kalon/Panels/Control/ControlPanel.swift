import SwiftUI

/// The control center: a column of pages, and the page in use. "panel.control.sound" opens it on its sound page.
enum ControlPanel: PanelKind {
    static let name = "control", width: CGFloat? = nil
    /// The graphs go on while other pages are open, so they have no gap when somebody comes back.
    static var needs: [Source] { LoadTrail.wanted(Skin.config) ? [SystemSource.shared] : [] }
    static func view(_ request: PanelRequest) -> some View {
        let editing = request.page == "edit"
        ControlButtons.shared.load(Skin.config, editing: editing)
        return Center(page: editing ? "home" : request.page ?? "home")
    }

    /// What the person chose in [control], with only things that exist.
    struct Choice {
        let pages: [ControlPage], cards: [HomeCard], sidebar: String, width: CGFloat
        init(_ config: Config) {
            pages = config.list("control", "pages").compactMap(ControlPage.find).filter { $0.exists() }
            cards = config.list("control", "cards").compactMap(HomeCard.init)
            sidebar = config.str("control", "sidebar")
            width = config.num("control", "width")
        }
    }

    private struct Center: View {
        @State var page: String
        @ObservedObject private var buttons = ControlButtons.shared
        private let choice = Choice(Skin.config)
        var body: some View {
            let pages = [ControlPage.home] + choice.pages
            let now = pages.first { $0.id == page } ?? ControlPage.find(page, in: Skin.config.dir) ?? pages[0]
            let listed = choice.sidebar != "none" && pages.contains { $0.id == now.id }
            HStack(alignment: .top, spacing: Measure.gap + 2) {
                if choice.sidebar != "none" { column(pages, now) }
                VStack(alignment: .leading, spacing: Measure.gap) {
                    if now.id != "home" { title(now, back: !listed) }
                    if now.id == "home", buttons.editing {
                        EditButtons().modifier(Arriving())
                    } else {
                        now.view(self.choice) { page = $0 }.id(now.id).modifier(Arriving())
                    }
                }.frame(width: choice.width, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: page) { buttons.editing = false }
            .onChange(of: buttons.editing, initial: true) { if buttons.editing { (NSApp.delegate as? PanelApp)?.takeKeyboard() } }
        }
        private func column(_ pages: [ControlPage], _ now: ControlPage) -> some View {
            let row = CGFloat(32)
            let space = CGFloat(3)
            let place = pages.firstIndex { $0.id == now.id } ?? 0
            return VStack(alignment: .leading, spacing: space) {
                // A page that is not in the column is one of a button on the first page.
                ForEach(pages) { item in PageButton(page: item, on: item.id == pages[place].id, wide: choice.sidebar == "full", height: row) { page = item.id } }
            }
            .background(alignment: .top) {
                // One highlight that travels, not one that goes out here and lights up there.
                RoundedRectangle(cornerRadius: Measure.inner).fill(ink("primary")).frame(height: row).offset(y: CGFloat(place) * (row + space))
                    .animation(Animation(.quickPlace), value: place)
            }
            .padding(5).frame(maxHeight: .infinity, alignment: .top).background(ink("on_surface/0.05"), in: RoundedRectangle(cornerRadius: Measure.card))
        }
        private func title(_ page: ControlPage, back: Bool) -> some View {
            HStack(spacing: 8) {
                if back { IconButton("chevron.left", "Back") { self.page = "home" } }
                Text(page.title).font(face(17, .bold))
                Spacer()
                if let settings = page.settings { IconButton("arrow.up.forward.app", "Open in System Settings", size: 12) { Actions.perform(settings) } }
                if let options = page.options { IconButton("gearshape.fill", "Options of \(page.title)") { Actions.perform(options) } }
            }.frame(minHeight: 32)
        }
    }
    /// A page comes in softly while the panel takes its size.
    private struct Arriving: ViewModifier {
        @State private var here = false
        func body(content: Content) -> some View {
            content.opacity(here ? 1 : 0).offset(y: here || Motion.still ? 0 : 8).onAppear {
                withAnimation(Animation(.init(x1: 0.34, y1: 0.88, x2: 0.34, y2: 1, time: 0.3))) { here = true }
            }
        }
    }
    private struct PageButton: View {
        let page: ControlPage, on: Bool, wide: Bool, height: CGFloat, action: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: action) {
                HStack(spacing: 9) {
                    Symbol(name: page.icon, size: 14).frame(width: 34, height: height)
                    if wide {
                        Text(page.title).fontWeight(.medium).fixedSize()
                        Spacer(minLength: 12)
                    }
                }.frame(width: wide ? 150 : nil, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(Pressed(depth: 0.9)).foregroundStyle(ink(on ? "on_primary" : "on_surface")).background(
                ink(over && !on ? "on_surface/0.1" : "none"), in: RoundedRectangle(cornerRadius: Measure.inner)
            )
            .onHover { over = $0 }.help(page.title).accessibilityLabel(page.title).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
