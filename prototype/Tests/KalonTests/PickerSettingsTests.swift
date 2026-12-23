import Foundation
import Testing

@testable import Kalon

/// Everything about the wallpaper picker is in one place: the page Colours, in its part about wallpapers.
@MainActor @Suite struct ThePickersSettings {
    private let model = SettingsModel(file: Home().file)

    /// None waits behind a button, because nobody looked for them there.
    @Test func eachOfThemShows() {
        let own = SettingsList.of("picker")
        #expect(own.count == 11 && own.allSatisfy { !$0.advanced && !$0.hidden && $0.section.isEmpty })
        #expect(SettingsList.of("wallpaper").allSatisfy { !["look", "blur", "tile_size"].contains($0.key) })
    }
    @Test(arguments: ["picker blur", "wallpaper picker", "honeycomb", "picture size", "how many hexagons"]) func theSearchLeadsThere(_ words: String) {
        #expect(model.find(words).found.first?.open == PanelRequest.pickerPage, "\(words)")
    }
    @Test func thePageOpensAtTheRightPart() {
        for (place, part) in [(PanelRequest.pickerPage, "wallpaper"), ("colors", "colours"), ("colors.wallpaper", "wallpaper")] {
            model.open(place)
            #expect(model.page == "colors" && model.colorsPart == part, "\(place)")
        }
    }
    @Test func itIsNoExtension() { #expect(!model.addOns.contains { $0.name.lowercased().contains("wallpaper") }) }
}
