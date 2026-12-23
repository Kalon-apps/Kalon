import AppKit
import Testing

@testable import Kalon

@MainActor @Suite struct PicturesOfAnExtension {
    init() { #expect(Project.ready) }
    @Test func onlyThoseInItsOwnFolder() throws {
        let home = Home("")
        let drawing = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><path d=\"M0 0h24v24H0z\"/></svg>"
        for place in ["extensions/a/logo.svg", "extensions/b/logo.svg", "extensions/a/logo.txt", "extensions/ab/x.svg"] { home.write(drawing, to: place) }
        try FileManager.default.createSymbolicLink(
            at: home.folder.appendingPathComponent("extensions/a/link.svg"), withDestinationURL: home.folder.appendingPathComponent("extensions/ab/x.svg"))
        #expect(FeedPanel.picture("logo.svg", of: "a", in: home.folder) != nil)
        for name in ["../b/logo.svg", "logo.txt", "gone.svg", "link.svg", "sparkles"] {
            #expect(FeedPanel.picture(name, of: "a", in: home.folder) == nil, "\(name)")
        }
        #expect(FeedPanel.picture("logo.svg", of: "../extensions/b", in: home.folder) == nil)
    }
    @Test func everyLogoOfAIUsageIsThere() throws {
        let folder = Project.store.appendingPathComponent("extensions/ai-usage")
        let script = try String(contentsOf: folder.appendingPathComponent("main.lua"), encoding: .utf8)
        let names = script.matches(of: #/icon = "([a-z]+\.svg)"/#).map { String($0.1) }
        #expect(names.count == 5)
        for name in names { #expect(NSImage(contentsOf: folder.appendingPathComponent(name))?.isValid == true, "\(name)") }
    }
}
