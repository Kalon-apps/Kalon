import AppKit
import Testing

@testable import Kalon

/// Made-up apps with made-up icons. Nothing here reads or presses a real one.
@MainActor enum MadeUp {
    static func icon(_ name: String, pid: pid_t, _ index: Int = 0, of count: Int = 1, middle: CGFloat = 100, said: String = "") -> MenuBarIcon {
        var icon = MenuBarIcon(
            id: MenuBarIcon.name("test.\(name)", index, of: count), name: name, bundle: "test.\(name)", pid: pid, index: index,
            element: AXUIElementCreateApplication(pid), hint: name, title: said)
        icon.count = count
        icon.said = said
        icon.middle = middle
        return icon
    }
    /// The widget with these icons in it, and what a click on it opens.
    final class Tray {
        let widget: MenuBarIconsWidget, source = MenuBarIconsSource.shared
        private(set) var opened: [MenuBarIcon] = []
        init(_ icons: [MenuBarIcon], _ settings: String = "") throws {
            #expect(Project.ready)
            Rehearsal.unseen = true
            source.apps.allowed = { true }
            source.take(icons)
            let config = Config(user: try Toml.parse(settings), dir: URL(fileURLWithPath: "/nowhere"))
            widget = MenuBarIconsWidget(
                Style(name: "tray", look: Look(config: config, theme: Theme(config: config, dark: true), vertical: false, thickness: 32)), MenuBarIconsKind.self)
            widget.opens = { [unowned self] icon, _, _ in opened.append(icon) }
            widget.refresh()
            fit()
        }
        deinit { MainActor.assumeIsolated { source.take([]) } }
        /// As the bar does it after news.
        func fit() { widget.frame = NSRect(x: 0, y: 0, width: widget.length, height: 32) }
        func news(_ icons: [MenuBarIcon]) {
            source.take(icons)
            widget.refresh()
            fit()
        }
        func pointer(_ on: Bool) {
            let event = NSEvent.enterExitEvent(
                with: on ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                trackingNumber: 0, userData: nil)!
            on ? widget.mouseEntered(with: event) : widget.mouseExited(with: event)
        }
        func click(_ place: Int) {
            let box = widget.parts[place].box
            widget.clicked(at: NSPoint(x: box.midX, y: box.midY))
        }
        var names: [String] { widget.parts.map(\.name) }
    }
}

@MainActor @Suite(.serialized) struct EachIconOpensItsOwnApp {
    /// What happened with Telegram and Rex. The pointer arrives, which makes the bar read the icons again, and while the hand is on its way
    /// the answer moves another icon under it.
    @Test func whatLiesUnderThePointerStaysThere() throws {
        let rex = MadeUp.icon("Rex", pid: 501)
        let telegram = MadeUp.icon("Telegram", pid: 502)
        let tray = try MadeUp.Tray([rex, telegram])
        tray.pointer(true)
        let seen = tray.widget.parts[1].box
        tray.news([telegram, rex])
        tray.widget.clicked(at: NSPoint(x: seen.midX, y: seen.midY))
        #expect(tray.opened.map(\.name) == ["Telegram"], "it was drawn there when the hand set out")
        tray.pointer(false)
        tray.widget.refresh()
        #expect(tray.names == ["Telegram", "Rex"], "the new order shows as soon as the pointer is gone")
    }
    @Test func oneThatComesOrGoesWaitsForThePointerToo() throws {
        let (rex, telegram, teams) = (MadeUp.icon("Rex", pid: 501), MadeUp.icon("Telegram", pid: 502), MadeUp.icon("Teams", pid: 503))
        let tray = try MadeUp.Tray([rex, telegram])
        tray.pointer(true)
        tray.news([teams, rex, telegram])
        tray.click(0)
        tray.news([telegram])
        tray.click(1)
        tray.click(0)
        #expect(tray.opened.map(\.name) == ["Rex", "Telegram"], "Rex is gone by the last click, so nothing opens in its place")
        tray.pointer(false)
        tray.widget.refresh()
        #expect(tray.names == ["Telegram"])
    }
    /// The number of the program and the place among its icons are those of now, not those when it was drawn.
    @Test func anAppThatStartedAgainIsFound() throws {
        let tray = try MadeUp.Tray([MadeUp.icon("Rex", pid: 501), MadeUp.icon("Telegram", pid: 502)])
        tray.pointer(true)
        tray.news([MadeUp.icon("Rex", pid: 777), MadeUp.icon("Telegram", pid: 502, 1, of: 2)])
        tray.click(0)
        tray.click(1)
        #expect(tray.opened.map(\.pid) == [777, 502] && tray.opened.last?.index == 1)
    }

    // MARK: in the panel, which asks the app again
    private func menu(_ index: Int, of count: Int, _ said: String) -> PanelRequest.AppMenu {
        .init(pid: 1, index: index, name: "A", count: count, said: said)
    }
    @Test func anIconIsFoundAgainAmongThoseOfItsApp() {
        #expect(menu(0, of: 1, "x").place(among: ["x"]) == 0)
        #expect(menu(0, of: 1, "x").place(among: ["new", "x"]) == 1, "another one came before it")
        #expect(menu(1, of: 2, "x").place(among: ["x"]) == 0, "the one before it went")
        #expect(menu(0, of: 1, "40°").place(among: ["41°"]) == 0, "the same icon says something else now")
        #expect(menu(1, of: 2, "x").place(among: ["y"]) == nil && menu(0, of: 1, "x").place(among: []) == nil, "it is gone, and no other takes its place")
        #expect(menu(1, of: 2, "").place(among: ["", "", ""]) == nil, "nobody can say which of these it was")
        #expect(menu(0, of: 1, "x").place(among: ["y", "z"]) == nil)
    }
    private let entries = [MenuEntry(title: "Open", enabled: true, checked: false, opens: false, element: AXUIElementCreateApplication(1))]
    /// Rex took a while to answer. By then Telegram had been clicked, and the menu of Rex came down anyway.
    @Test func aLateAnswerOpensNothing() {
        let rex = menu(0, of: 1, "Rex")
        var wanted = true
        func outcome(_ entries: [MenuEntry]) -> String {
            switch rex.outcome(icons: ["Rex"], entries: { _ in entries }, wanted: { wanted }) {
            case .entries: "menu"
            case .press(let place): "press \(place)"
            case .nothing: "nothing"
            }
        }
        #expect(outcome([]) == "press 0" && outcome(entries) == "menu")
        wanted = false
        #expect(outcome([]) == "nothing" && outcome(entries) == "nothing")
    }
}
