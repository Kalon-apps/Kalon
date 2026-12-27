import Testing

@testable import Kalon

/// Shortcuts that work in every app.
@MainActor @Suite struct ShortcutsForEveryApp {
    @Test func theyAreReadAsTheyAreWritten() throws {
        let keys = try #require(Keys.hot("ctrl+cmd+="))
        #expect(keys.modifiers == 0x1100)  // control and command, as Carbon counts them
        #expect(Keys.hot("cmd+ctrl+=")! == keys && Keys.hot("Control + Command + =")! == keys)
        #expect(Keys.hot("shift+alt+f5")! == (96, 0x0A00) && Keys.hot("f5")! == (96, 0))
    }
    /// A letter alone would be gone from every app.
    @Test(arguments: ["", "a", "shift+a", "=", "cmd", "cmd+", "hyper+a", "cmd+nothing", "cmd+a+b"]) func othersAreNone(_ words: String) {
        #expect(Keys.hot(words) == nil)
    }
    @Test func theyAreWrittenOut() {
        #expect(Keys.spoken("ctrl+cmd+=") == "Ctrl + Cmd + =" && Keys.spoken("alt+shift+pageup") == "Option + Shift + Page Up" && Keys.spoken("cmd+z") == "Cmd + Z")
    }
}
