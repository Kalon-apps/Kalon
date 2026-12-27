import Foundation
import Testing

@testable import Kalon

/// Everything about the wallpaper picker is in one place: the page Colours, in its part about wallpapers.
@MainActor @Suite struct ThePickersSettings {
    private let model = SettingsModel(file: Home().file)

    /// None waits behind a button, because nobody looked for them there.
    @Test func eachOfThemShows() {
        let own = SettingsList.of("picker")
        #expect(own.count == 13 && own.allSatisfy { !$0.advanced && !$0.hidden })
        #expect(SettingsList.of("wallpaper").allSatisfy { !["look", "blur", "tile_size"].contains($0.key) })
    }
    @Test(arguments: ["picker blur", "wallpaper picker", "honeycomb", "picture size", "how many hexagons"]) func theSearchLeadsThere(_ words: String) {
        #expect(model.find(words).found.first?.open == PanelRequest.pickerPage, "\(words)")
    }
    @Test func thePageOpensAtTheRightPart() {
        for (place, part) in [(PanelRequest.pickerPage, "picker"), ("colors", "colours"), ("colors.wallpaper", "wallpaper")] {
            model.open(place)
            #expect(model.page == "colors" && model.colorsPart == part, "\(place)")
        }
    }
    /// How large it is comes before how it looks.
    @Test func theSizeStandsAtTheTop() {
        #expect(model.groups(SettingsList.of("picker"), .picker).first?.first.prefix(5).map(\.name) == ["Width", "Height", "How it looks", "Rows", "Pictures in a row"])
        for key in ["width", "height"] {
            let setting = SettingsList.of("picker").first { $0.key == key }
            #expect(setting?.min == 10 && setting?.max == 100 && setting?.fallback as? Double == 100)
        }
    }
    @Test func itIsNoExtension() { #expect(!model.addOns.contains { $0.name.lowercased().contains("wallpaper") }) }
}
