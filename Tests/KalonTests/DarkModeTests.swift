import AppKit
import Testing

@testable import Kalon

/// The button "Dark mode" turns macOS, and Kalon with it, also where Kalon does not follow macOS.
@MainActor @Suite(.serialized) struct DarkModeButton {
    init() { #expect(Project.ready) }

    @Test func itAsksForBoth() {
        let notes = Notebook(), before = Bridges.current
        defer { Bridges.current = before }
        Bridges.current = notes
        let screen = ScreenSource()
        var macOS: [Bool] = []
        screen.setDark = { macOS.append($0) }
        screen.toggleDark()
        #expect(macOS.count == 1 && notes.said == ["change mode.\(macOS.first == true ? "dark" : "light")"], "\(macOS) \(notes.said)")
    }
    /// With "auto" Kalon follows macOS by itself, and the file stays as it is.
    @Test(arguments: [("mode = \"dark\"", false), ("mode = \"light\"", false), ("mode = \"auto\"", true), ("", true)])
    func onlyAFixedSideIsWritten(_ line: String, _ follows: Bool) throws {
        #expect(Theme.followsMac(try Home().config("[theme]\n" + line)) == follows)
    }
}
