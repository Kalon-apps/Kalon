import AppKit
import Testing

@testable import Kalon

@MainActor @Suite struct MicrophoneAndCameraSign {
    @Test func onlyTheAppsOfWhatItWatchesAreNamed() {
        func named(_ watch: String, screen: Bool = false) -> [String] {
            PrivacyKind.apps(listening: ["Voice"], watching: ["Video"], recording: ["Film"], watch: watch, screen: screen)
        }
        #expect(named("microphone") == ["Voice"])
        #expect(named("camera") == ["Video"])
        #expect(named("both") == ["Voice", "Video"])
        #expect(named("both", screen: true) == ["Voice", "Video", "Film"])
    }
    @Test func whatWasReadBeforeItStoppedIsForgotten() {
        let source = PrivacySource()
        source.watchesScreen = true
        source.hear(["scr": ["Film"]])
        #expect(source.recording == ["Film"])
        source.stop()
        source.name()
        #expect(source.recording.isEmpty)
    }
}

@MainActor @Suite struct PicturesInSettings {
    @Test(arguments: [("dark", "night"), ("light", "day")])
    func areThoseOfTheFolderInUse(mode: String, folder: String) throws {
        let config = try Home().config(
            "[theme]\nmode = \"\(mode)\"\n[wallpaper]\nfolder = \"~/all\"\nlight_folder = \"~/day\"\ndark_folder = \"~/night\"\n")
        #expect(SettingsModel.picturesFolder(config).lastPathComponent == folder)
    }
}

/// Every key the launcher has a name for is written with that name, and pressed by it.
@MainActor @Suite struct ShortcutNames {
    @Test(arguments: [(UInt16(50), "grave"), (115, "home"), (116, "pageup"), (117, "forwarddelete"), (119, "end"), (121, "pagedown")])
    func theFieldAndThePressKnowTheSameKeys(code: UInt16, name: String) throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .option, timestamp: 0, windowNumber: 0, context: nil, characters: "`",
                charactersIgnoringModifiers: "`", isARepeat: false, keyCode: code))
        #expect(ShortcutControl.combo(event) == "alt+" + name)
        #expect(Keys.code(name, typed: { _ in nil }) == CGKeyCode(code))
    }
    @Test(arguments: [("enter", CGKeyCode(36)), ("esc", 53), ("backspace", 51)])
    func otherNamesOfTheSameKeys(name: String, code: CGKeyCode) { #expect(Keys.code(name, typed: { _ in nil }) == code) }
}
