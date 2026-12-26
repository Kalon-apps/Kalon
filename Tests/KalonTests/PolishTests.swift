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
