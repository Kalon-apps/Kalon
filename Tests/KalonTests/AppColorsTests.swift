import AppKit
import Testing

@testable import Kalon

@MainActor @Suite struct TheListOfColouredApps {
    init() { #expect(Project.ready) }

    @Test func itsColoursAreTheOnesItUsesMost() {
        let text = (1...8).map { n in String(repeating: "#00000\(n) ", count: n == 1 ? 9 : n) }.joined() + "#abc #1234567 #ABCDEF"
        #expect(ColoredApp.colors([text]) == ["#000001", "#000004", "#000005", "#000006", "#000007", "#000008"])
        #expect(ColoredApp.colors([""]) == [])
    }
    @Test func anotherThemeChosenThereIsSaidCalmly() {
        let tip = "If Obsidian shows another theme, choose Kalon under Settings, Appearance."
        #expect(ColoredApp.state(.elsewhere, tip: tip, trouble: nil) == .yours(tip))
        #expect(ColoredApp.state(.elsewhere, tip: nil, trouble: nil) == .behind("Its own settings choose another theme now"))
        #expect(ColoredApp.state(.older, tip: tip, trouble: "No room") == .behind("No room") && ColoredApp.state(.good, tip: tip, trouble: nil) == .good)
    }
    @Test func aColourModeGoesWhereItBelongs() {
        let home = Home("[theme]\nstyle = \"muted\"\n")
        let model = SettingsModel(file: home.file)
        model.choose(style: "vivid")
        #expect(model.mix.general == "vivid")
        let other = URL(fileURLWithPath: "/pictures/some where.jpg")
        model.keep("duet", for: other)
        #expect(model.mix.style(other) == "duet" && model.config.problems == [])
        model.keep(nil, for: other)
        #expect(model.mix.style(other) == "vivid")
        model.star(.wallpaper, "a.jpg")
        model.star(.wallpaper, "b.jpg")
        model.star(.wallpaper, "a.jpg")
        #expect(model.favorites(.wallpaper) == ["b.jpg"] && model.config.problems == [])
    }
}
