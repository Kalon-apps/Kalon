import SwiftUI

struct Page: Identifiable {
    let id: String, name: String, icon: String, about: String, words: String
    static let all = [
        Page(
            id: "bar", name: "Bar", icon: "menubar.rectangle", about: "What is in the bar, and where. Click a widget to change it.",
            words: "layout position screen edge top bottom left right order add remove move widgets group"),
        Page(id: "look", name: "Look", icon: "paintbrush", about: "Applies everywhere. A single widget can still differ.", words: "theme style appearance bar"),
        Page(
            id: "colors", name: "Colours", icon: "photo.on.rectangle", about: "From your wallpaper, or a fixed palette.",
            words: "theme palette wallpaper background picture dark light ink mode scheme vivid muted pastel material favourites"),
        Page(
            id: "apps", name: "App colours", icon: "swatchpalette", about: "Your other apps in the same colours as the bar.",
            words: "theme terminal kitty ghostty zed obsidian templates follow sync"),
        Page(
            id: "control", name: "Control center", icon: "switch.2", about: "Switches, sound, weather and more, in one panel.",
            words: "quick settings toggles panel weather town calendar meetings holidays events"),
        Page(
            id: "notifications", name: "Notifications", icon: "bell", about: "Messages from apps, and small signs when something changes.",
            words: "banners toasts pop-ups popups osd volume brightness disturb focus"),
        Page(
            id: "launcher", name: "Launcher", icon: "command", about: "What \(LauncherApp.name) shows, how it looks, and its keys.",
            words: LauncherApp.word + " search hotkey shortcut keys apps rows"),
        Page(
            id: "extensions", name: "Extensions", icon: "puzzlepiece.extension", about: "Everything you can add, to the bar and to the launcher.",
            words: "plugins install store features commands scripts"),
        Page(
            id: "desktops", name: "Desktops", icon: "macwindow.on.rectangle", about: "Your whole desktop under a name, to switch to with a click.",
            words: "save desktop profile theme preset wallpaper colours bar launcher file manager switch rename"),
        Page(
            id: "zoom", name: "Zoom", icon: "plus.magnifyingglass", about: "Makes the whole screen larger around the pointer, step by step.",
            words: "magnify magnifier enlarge larger screen accessibility shortcut keys"),
        Page(
            id: "about", name: "About", icon: OwnPicture.word, about: "What Kalon is, and whose work is in it.",
            words: "kalon version build licence license credits thanks icon picture"),
    ]
}

struct SettingsWindow: View {
    @ObservedObject var m: SettingsModel
    /// As wide as the three buttons of the window need, which stand on it.
    static let narrowSide: CGFloat = 78
    var body: some View { GeometryReader { g in content(narrow: g.size.width < 860) }.onChange(of: m.page, initial: true) { m.meetLauncher() } }
    @ViewBuilder private func content(narrow: Bool) -> some View {
        let page = Page.all.first { $0.id == m.page } ?? Page.all[0]
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(Page.all.enumerated()), id: \.element.id) { number, p in
                    Button {
                        m.open(p.id)
                    } label: {
                        HStack(spacing: 10) {
                            Symbol(name: p.icon, size: 13).frame(width: 20)
                            if !narrow {
                                Text(p.name).fontWeight(.medium)
                                Spacer()
                            }
                        }.padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(number < 9 ? "\(p.name) (⌘\(number + 1))" : p.name).foregroundStyle(
                        ink(p.id == m.page && m.query.isEmpty ? "on_primary" : "on_surface")
                    ).background(
                        ink(p.id == m.page && m.query.isEmpty ? "primary" : "none"), in: RoundedRectangle(cornerRadius: 9))
                }
                Spacer()
                if let p = m.problem {
                    HStack(alignment: .top, spacing: 7) {
                        Symbol(name: "exclamationmark.triangle.fill", size: 11)
                        if !narrow { Text(p).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true) }
                    }.foregroundStyle(ink("error")).padding(10).help(p)
                }
                Row {
                    m.undo()
                } label: {
                    side("Undo", "arrow.uturn.backward", narrow)
                }.help("Undo the last change").disabled(!m.canUndo).opacity(m.canUndo ? 1 : 0.4)
                Row {
                    NSWorkspace.shared.open(m.file.url)
                } label: {
                    side("Settings file", "doc.text", narrow)
                }.help("Open the settings file")
            }.padding(narrow ? 18 : 12).padding(.top, 34).frame(width: narrow ? SettingsWindow.narrowSide : 196).background(ink("on_surface/0.04"))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 16) {
                    heading(page)
                    Spacer(minLength: 0)
                    SearchField(m: m)
                }.padding(.horizontal, 26).padding(.top, 34).padding(.bottom, 16)
                if searching {
                    scroll { ResultsPage(m: m) }
                } else {
                    switch m.page {
                    case "look": scroll { LookPage(m: m) }
                    case "colors": scroll { ColorsPage(m: m) }
                    case "apps": scroll { AppsPage(m: m) }
                    case "control": scroll { ControlCenterPage(m: m) }
                    case "notifications": scroll { NotificationSettingsPage(m: m) }
                    case "extensions": scroll { ExtensionsPage(m: m) }.id(m.addOn)
                    case "launcher": scroll { LauncherPage(m: m) }.id(m.launcherPart)
                    case "desktops": scroll { DesktopsPage(m: m) }
                    case "zoom": scroll { ZoomPage(m: m) }
                    case "about": scroll { AboutPage(eink: m.config.flag("theme", "eink"), skin: Skin.version) }
                    default: if let widget = m.widget { scroll { WidgetPage(m: m, pick: widget) }.id(widget) } else { scroll { BarPage(m: m) } }
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.font(.system(size: 13)).foregroundStyle(ink("on_surface")).background(ink("surface")).ignoresSafeArea().tint(ink("primary")).environment(
            \.colorScheme, Skin.theme.dark ? .dark : .light
        )
        .overlay(alignment: .bottom) {
            if let w = m.working ?? m.note {
                HStack(spacing: 8) {
                    if m.working != nil { ProgressView().controlSize(.small) }
                    Text(w)
                }.padding(.horizontal, 16).padding(.vertical, 10).background(ink("surface_container_high"), in: Capsule()).padding(18).onTapGesture {
                    m.note = nil
                }
            }
        }
    }
    private var searching: Bool { !m.query.trimmingCharacters(in: .whitespaces).isEmpty }
    @ViewBuilder private func heading(_ page: Page) -> some View {
        if !searching, let inner = page.id == "bar" ? m.widget : page.id == "extensions" ? m.addOn : nil {
            Button {
                m.widget = nil
                m.addOn = nil
            } label: {
                HStack(spacing: 7) {
                    Symbol(name: "chevron.left", size: 14)
                    Text(page.name).font(.system(size: 22, weight: .bold))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).keyboardShortcut("[", modifiers: .command).help("Back").accessibilityHint(inner)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Text(searching ? "Search" : page.name).font(.system(size: 22, weight: .bold))
                Text(searching ? "Change a setting right here, or open its page." : page.about).foregroundStyle(ink("on_surface_variant"))
            }
        }
    }
    private func side(_ t: String, _ icon: String, _ narrow: Bool) -> some View {
        HStack(spacing: 10) {
            Symbol(name: icon, size: 12).frame(width: 20)
            if !narrow { Text(t) }
        }
    }
    private func scroll<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        Scroller {
            VStack(alignment: .leading, spacing: 20) { c() }.padding(.horizontal, 26).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
