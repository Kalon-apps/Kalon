import AppKit
import Testing

@testable import Kalon

/// The colours the bar wears while a wallpaper is only looked at.
@MainActor @Suite(.serialized) struct TryingColoursOn {
    private let home = Home("[theme]\nmode = \"dark\"\n"), preview = ColorPreview()
    private final class Count { var drawn = 0 }
    private let count = Count()
    init() throws {
        #expect(Project.ready)
        preview.changed = { [count] in count.drawn += 1 }
        try use("")
    }
    private func use(_ theme: String, real: Data? = nil) throws {
        let config = try home.config("[theme]\nmode = \"dark\"\n" + theme)
        preview.use(config, Theme(config: config, file: home.folder.appendingPathComponent("none"), data: real))
    }
    private func colors(_ hue: Double) throws -> Data { try #require(WallpaperColors.palette(PictureColors(hue: hue, chroma: 0.2), .vivid)) }

    @Test func theBarWearsThemAndTakesThemOffAgain() throws {
        preview.wear(try colors(30))
        let first = try #require(preview.theme)
        #expect(first.dark && count.drawn == 1)
        preview.wear(try colors(30))
        #expect(count.drawn == 1, "nothing new")
        preview.wear(try colors(200))
        #expect(preview.theme?.roles != first.roles && count.drawn == 2)
        preview.end()
        #expect(preview.theme == nil && count.drawn == 3)
        preview.end()
        #expect(count.drawn == 3)
    }
    @Test(arguments: ["source = \"nord\"", "colors = \"/my/colours.json\""]) func aFixedPaletteStays(_ theme: String) throws {
        try use(theme)
        preview.wear(try colors(30))
        #expect(preview.theme == nil && count.drawn == 0)
    }
    /// Working out the colours for all apps takes a second. The old ones must not come back in between.
    @Test func whatWasTakenStaysUntilItIsReal() throws {
        let new = try colors(30)
        preview.wear(new)
        preview.keep()
        preview.end()
        #expect(preview.theme != nil && count.drawn == 1)
        try use("")
        #expect(preview.theme != nil, "something else in the settings changed")
        try use("", real: new)
        #expect(preview.theme == nil && count.drawn == 1, "the same colours, so the bar is not drawn for it")
    }
    @Test func itIsNotKeptForEver() async throws {
        preview.patience = 0.05
        preview.wear(try colors(30))
        preview.keep()
        preview.end()
        #expect(await wait(20) { preview.theme == nil } && count.drawn == 2)
    }
    @Test func aPaletteChosenMeanwhileWins() throws {
        preview.wear(try colors(30))
        preview.keep()
        try use("source = \"nord\"")
        #expect(preview.theme == nil)
    }
    @Test func theyAreTheColoursThatWillCome() throws {
        let source = PictureColors(hue: 120, chroma: 0.15)
        let written = home.folder.appendingPathComponent("colours.json")
        let data = try #require(WallpaperColors.palette(source, .soft))
        try data.write(to: written)
        for eink in [false, true] {
            let config = try home.config("[theme]\nmode = \"light\"\ncolors = \"\(written.path)\"\neink = \(eink)")
            #expect(Theme(config: config, data: data, worn: true).roles == Theme(config: config).roles)
        }
    }

    // MARK: over the wire
    /// A panel program that says these lines, and ends when it is told anything.
    private func client(_ replies: [PanelReply]) throws -> PanelClient {
        let lines = replies.map { String(decoding: Wire.line($0), as: UTF8.self) }.joined(separator: "\n") + "\n"
        home.write(lines, to: "lines")
        let client = PanelClient {
            .init(program: "/bin/sh", arguments: ["-c", "read a; cat \"$0\"; read b", home.folder.appendingPathComponent("lines").path])
        }
        let config = try home.config("[theme]\nmode = \"dark\"")
        client.preview.use(config, Theme(config: config, file: home.folder.appendingPathComponent("none")))
        return client
    }
    @Test func aLostConnectionBringsTheOldOnesBack() async throws {
        let before = home.text()
        let client = try client([.preview(try colors(30))])
        client.toggle("wallpapers", under: .zero)
        #expect(await wait(20) { client.preview.theme != nil })
        #expect(client.isOpen && home.text() == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.folder.path).sorted() == ["kalon.toml", "lines"], "nothing was written")
        client.held()  // says nothing to a picker
        client.toggle("shelf", under: .zero)
        #expect(client.preview.theme == nil, "another panel took its place")
        #expect(await wait(20) { !client.isOpen })
    }
    @Test func whenTheProgramEndsByItself() async throws {
        let client = try client([.preview(try colors(30))])
        client.toggle("wallpapers", under: .zero)
        #expect(await wait(20) { client.preview.theme != nil })
        client.toggle("wallpapers", under: .zero)  // closes it, as the same shortcut does
        #expect(client.preview.theme == nil && !client.isOpen)
        #expect(await wait(20) { !client.isRunning })
    }
    @Test func theLookChosenWithTabReachesTheBar() {
        guard case .pickerLook("wall")? = Wire.read(PanelReply.self, Wire.line(PanelReply.pickerLook("wall"))) else {
            Issue.record("the bar does not understand it")
            return
        }
    }
    /// Back from a preview to the small pictures. The picker stays open.
    @Test func theyEndWithThePreview() async throws {
        let client = try client([.preview(try colors(30)), .previewEnded, .preview(try colors(200)), .previewEnded])
        var worn: [Bool] = []
        client.preview.changed = { [weak client] in worn.append(client?.preview.theme != nil) }
        client.toggle("wallpapers", under: .zero)
        #expect(await wait(20) { worn.count == 4 })
        #expect(worn == [true, false, true, false] && client.isOpen)
        client.quit()
    }
    @Test func returnKeepsThemThoughThePickerCloses() async throws {
        let client = try client([.preview(try colors(30)), .previewKept, .closed])
        client.toggle("wallpapers", under: .zero)
        #expect(await wait(20) { !client.isOpen })
        #expect(client.preview.theme != nil)
        client.quit()
    }
}
