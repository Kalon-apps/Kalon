import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// Which buttons the control center has, where they stand and how large they are.
@Suite struct TheOrderOfTheButtons {
    private let home = Home()
    init() { #expect(Project.ready) }
    private static let file = """
        # mine
        [control]
        sidebar = "none"
        shortcuts = ["wifi", "lock", "awake"]  # these
        width = 500

        """
    private func order(_ text: String = file) throws -> ButtonOrder { ButtonOrder(try home.config(text)) }
    /// What the file says after this.
    private func after(_ text: String = file, _ change: (inout ButtonOrder) -> Void) throws -> String {
        let config = try home.config(text)
        var order = ButtonOrder(config)
        change(&order)
        let new = order.text(text, instead: config)
        #expect(ButtonOrder(try home.config(new)) == order, "it reads as it was written")
        return new
    }

    @Test func everyChangeIsInTheFile() throws {
        #expect(try after { $0.arrange(["awake", "wifi", "lock"]) } == Self.file.replacingOccurrences(of: #"["wifi", "lock", "awake"]"#, with: #"["awake", "wifi", "lock"]"#))
        #expect(try after { $0.move("lock", by: -1) }.contains(#"shortcuts = ["lock", "wifi", "awake"]  # these"#))
        #expect(try after { $0.add("music") }.contains(#"["wifi", "lock", "awake", "music"]  # these"#))
        #expect(try after { $0.remove("lock") }.contains(#"["wifi", "awake"]"#))
        #expect(try after { $0.remove("wifi"); $0.remove("lock"); $0.remove("awake") }.contains("shortcuts = []"), "none at all is a choice")
        let small = try after { $0.resize("lock", small: true) }
        #expect(small.contains(#"small = ["lock"]"#) && small.contains("# mine") && small.contains("width = 500"))
        #expect(try after(small) { $0.resize("lock", small: false) } == Self.file, "and nothing is left of it")
        #expect(try !after(small) { $0.remove("lock") }.contains("small"))
    }
    @Test func whatChangesNothingWritesNothing() throws {
        #expect(try after { _ in } == Self.file)
        #expect(try after { $0.move("wifi", by: -1); $0.move("awake", by: 1); $0.add("lock"); $0.remove("gone"); $0.resize("lock", small: false) } == Self.file)
        #expect(try after("") { $0.add("lock"); $0.remove("lock") } == "", "the usual ones need no line")
    }
    /// "Words on the buttons" switched off, as it was before there were two sizes.
    @Test func withoutWordsAllAreSmall() throws {
        let file = "[control]\nshortcuts = [\"wifi\", \"lock\"]\nlabels = false\n"
        let old = try order(file)
        #expect(old.isSmall("wifi") && old.isSmall("lock"))
        #expect(try !after(file) { $0.add("music") }.contains("small"))
        // The first that gets its words back leaves the others small.
        let new = try after(file) { $0.resize("lock", small: false) }
        #expect(new.contains(#"small = ["wifi"]"#) && !new.contains("labels"))
        #expect(try order(new).isSmall("wifi") && !order(new).isSmall("lock"))
    }
    @Test func namesNobodyKnowsAreSaid() throws {
        let config = try home.config("[control]\nsmall = [\"lock\", \"gone\"]\n")
        #expect(config.problems.count == 1 && config.problems.first?.contains("gone") == true && ButtonOrder(config).small == ["lock"])
    }
    @Test func anExtensionThatIsRemovedLeavesNoSize() throws {
        home.add("test-size")
        home.write("[control]\nshortcuts = [\"wifi\", \"test-size\"]\nsmall = [\"test-size\"]\n")
        SettingsModel(file: home.file).leave("test-size")
        #expect(home.text()?.contains("test-size") == false && home.text()?.contains("small") == false)
    }

    // MARK: rows
    private func rows(_ widths: [Int]) -> String { ButtonGrid.places(widths).map { "\($0.row)\($0.column)" }.joined(separator: " ") }
    @Test func threeWithWordsOrSixSmallInARow() {
        #expect(rows([2, 2, 2, 2]) == "00 02 04 10" && rows([1, 1, 1, 1, 1, 1, 1]) == "00 01 02 03 04 05 10")
        #expect(rows([2, 1, 2, 2, 1]) == "00 02 03 10 12", "one with words is never cut in two")
        #expect(rows([]).isEmpty)
    }
}

/// The buttons being arranged in the control center itself.
@Suite(.serialized) @MainActor struct EditingTheButtons {
    private let home = Home(), notes = Notebook(), buttons = ControlButtons.shared
    init() throws {
        #expect(Project.ready)
        home.add("test-other", name: "Other")
        if Skin.config == nil { Skin.use(try config()) }  // others may be drawing with theirs
        buttons.load(try config(), editing: true)
    }
    private func config() throws -> Config { try home.config("[control]\nshortcuts = [\"wifi\", \"lock\", \"awake\"]\n") }
    /// Other suites listen there meanwhile.
    private func heard(_ work: () throws -> Void) rethrows -> [String] {
        notes.said = []
        let before = Bridges.current
        Bridges.current = notes
        defer { Bridges.current = before }
        try work()
        return notes.said
    }

    @Test func aChangeShowsAtOnceAndIsSentOnce() {
        #expect(heard { buttons.change { $0.move("awake", by: -1) } } == ["buttons wifi awake lock"])
        #expect(buttons.order.list == ["wifi", "awake", "lock"])
        #expect(heard { buttons.change { $0.move("wifi", by: -1) } }.isEmpty, "it is the first already")
    }
    @Test func whatCanBeAddedAreTheOthers() {
        #expect(buttons.others.contains("test-other") && buttons.others.contains("music") && !buttons.others.contains("lock"))
        _ = heard { buttons.change { $0.add("test-other") } }
        #expect(!buttons.others.contains("test-other"))
        _ = heard { buttons.change { $0.remove("lock") } }
        #expect(buttons.others.contains("lock"))
    }
    @Test func allOfItWithKeys() {
        func press(_ key: KeyEquivalent, _ held: EventModifiers = [], on name: String) -> (next: String?, said: [String]) {
            var next: String?
            let said = heard { next = buttons.press(key, held, on: name) }
            return (next, said)
        }
        #expect(press(.rightArrow, on: "wifi") == ("lock", []) && press(.leftArrow, on: "wifi") == ("wifi", []) && press(.downArrow, on: "awake") == (buttons.others[0], []))
        #expect(press(.rightArrow, .command, on: "wifi") == ("wifi", ["buttons lock wifi awake"]))
        #expect(press(.upArrow, .option, on: "wifi") == ("wifi", ["buttons wifi lock awake"]))
        #expect(press(.space, on: "lock") == ("lock", ["buttons wifi lock- awake"]) && press(.return, on: "lock") == ("lock", ["buttons wifi lock awake"]))
        #expect(press(.delete, on: "awake") == ("lock", ["buttons wifi lock"]))
        #expect(press(.return, on: "music") == ("music", ["buttons wifi lock music"]))
        #expect(press(.delete, on: "session") == ("session", []) && press(.rightArrow, .command, on: "session") == ("session", []))
        #expect(press("x", on: "wifi") == (nil, []) && press(.space, on: "gone") == (nil, []))
    }
    @Test func theEditButtonAndDone() {
        #expect(buttons.editing)
        _ = ControlPanel.view(PanelRequest(kind: "control", anchor: .zero, bar: .zero, edge: "top"))
        #expect(!buttons.editing, "a new one is never opened in the middle of it")
        _ = ControlPanel.view(PanelRequest(kind: "control.edit", anchor: .zero, bar: .zero, edge: "top"))
        #expect(buttons.editing && Actions.panels.contains { $0.name == "panel.control.edit" })
    }
    @Test func itArrivesAtTheBar() throws {
        var order = ButtonOrder(try config())
        order.resize("lock", small: true)
        guard case .buttons(let new) = Wire.read(PanelReply.self, Wire.line(PanelReply.buttons(order))) else {
            Issue.record("it did not arrive")
            return
        }
        #expect(new == order)
    }
    /// With real mouse events, in a window nobody sees.
    @Test func aButtonIsDraggedToItsPlace() async throws {
        // Its own, because this takes a while and others listen at the bridge.
        let buttons = ControlButtons()
        var sent: [[String]] = []
        buttons.put = { sent.append($0.list) }
        buttons.load(try config(), editing: true)
        let view = VStack(alignment: .leading, spacing: Measure.gap) { EditButtons(buttons: buttons) }.frame(width: 440).font(face(13))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = EagerHost(rootView: view)
        window.contentView = host
        Rehearsal.unseen = true
        Rehearsal.hide(window)
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        // The window took the height of what is in it. The buttons are below the title and the note.
        let line = host.frame.height - 32 - Measure.gap - 16 - Measure.gap - ShortcutTile.height / 2
        func send(_ kind: NSEvent.EventType, _ x: CGFloat) async throws {
            window.sendEvent(
                NSEvent.mouseEvent(
                    with: kind, location: NSPoint(x: x, y: line), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            try await Task.sleep(for: .milliseconds(25))
        }
        try await send(.leftMouseDown, 70)
        for x in [80, 120, 200, 300, 400] { try await send(.leftMouseDragged, CGFloat(x)) }
        #expect(sent.isEmpty, "only when it is let go")
        try await send(.leftMouseUp, 400)
        #expect(await wait(2) { buttons.order.list == ["lock", "awake", "wifi"] } && sent == [["lock", "awake", "wifi"]], "\(buttons.order.list)")
        try await Task.sleep(for: .milliseconds(300))
        try await send(.leftMouseDown, 70)
        try await send(.leftMouseUp, 70)
        #expect(await wait(2) { buttons.order.isSmall("lock") }, "a click changes the size")
    }
}
