import AppKit
import Testing

@testable import dbar

@MainActor @Suite struct TheListOfColouredApps {
    init() { #expect(Project.ready) }

    @Test func itsColoursAreTheOnesItUsesMost() {
        let text = (1...8).map { n in String(repeating: "#00000\(n) ", count: n == 1 ? 9 : n) }.joined() + "#abc #1234567 #ABCDEF"
        #expect(ColoredApp.colors([text]) == ["#000001", "#000004", "#000005", "#000006", "#000007", "#000008"])
        #expect(ColoredApp.colors([""]) == [])
    }
    @Test func aColourModeGoesWhereItBelongs() {
        let home = Home("[theme]\nstyle = \"muted\"\n")
        let model = SettingsModel(file: home.file)
        model.choose(style: "vivid")
        #expect(model.mix.general == "vivid")
        let other = URL(fileURLWithPath: "/pictures/some where.jpg")
        model.pick(other)
        model.choose(style: "duet")
        #expect(model.pickedStyle == "duet" && model.mix.general == "vivid" && model.mix.own(other) == nil)  // only looked at so far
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
