import AppKit
import Testing

@testable import dbar

@MainActor @Suite struct TheListOfColouredApps {
    init() { #expect(Project.ready) }

    @Test func anAppThatFellBehindIsSeen() {
        let now = Date()
        func state(_ ages: [Double?]) -> ColoredApp.State { ColoredApp.state(written: ages.map { $0.map { now.addingTimeInterval(-$0) } }, newest: now) }
        #expect(state([0, 2]) == .good)
        for ages: [Double?] in [[0, 4000], [nil], [], [0, nil]] { #expect(state(ages) != .good, "\(ages)") }
        #expect(ColoredApp.state(written: [now], newest: nil) != .good)
    }
    @Test func itsColoursAreTheOnesItUsesMost() {
        let text = (1...8).map { n in String(repeating: "#00000\(n) ", count: n == 1 ? 9 : n) }.joined() + "#abc #1234567 #ABCDEF"
        #expect(ColoredApp.colors([text]) == ["#000001", "#000004", "#000005", "#000006", "#000007", "#000008"])
        #expect(ColoredApp.colors([""]) == [])
    }
    @Test func theFilesOfEachAppAreFound() {
        let text =
            "[templates.zed]\noutput_path = \"~/z.json\"\n\n[templates.kitty-light]\noutput_path = \"/k/l\"\n\n[templates.kitty-dark]\noutput_path = \"/k/d\"\n"
        #expect(ThemedApps.files(text)["Kitty"]?.map(\.path) == ["/k/l", "/k/d"])
        let off = ThemedApps.set(text, "Zed", on: false, keep: "")
        #expect(ThemedApps.files(off)["Zed"] == nil && ThemedApps.files(off).count == 1)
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
