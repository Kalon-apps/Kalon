import AppKit
import SwiftUI
import Testing

@testable import Kalon

@MainActor @Suite struct AboutKalon {
    init() {
        #expect(Project.ready)
        OwnPicture.folder = Project.folder.appendingPathComponent("Resources")
    }
    @Test func thePageIsThereAndOpensByItsName() throws {
        #expect(Page.all.last?.id == "about")
        #expect(Actions.isNamed("settings.about"))
        let model = SettingsModel(file: Home("").file)
        model.open("about")
        #expect(model.page == "about")
    }
    @Test func itIsFoundByWhatPeopleTypeForIt() {
        let model = SettingsModel(file: Home("").file)
        for word in ["about", "version", "licence", "credits"] {
            #expect(model.find(word).jumps.contains { $0.open == "about" }, "\(word)")
        }
    }
    @Test func itSaysWhichKalonThisIs() {
        #expect(AboutPage.version(["CFBundleShortVersionString": "1.2", "CFBundleVersion": "34", "KalonCommit": "abc1234"]) == "1.2, build 34 (abc1234)")
        #expect(AboutPage.version([:]) == "Not packaged")
    }
    /// Whoever wrote a part of Kalon is named, as the notices beside that part ask.
    @Test func everyNoticeHasItsCredit() throws {
        let folder = Project.folder
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter {
            $0.lastPathComponent.hasSuffix("LICENSE.txt") && !$0.pathComponents.contains { [".build", "build", "vendor"].contains($0) }
        }
        #expect(files.count >= 4)
        let said = AboutPage.credits.map { $0.name + $0.by }.joined(separator: " ")
        for (word, holder) in [("LUA", "Lua.org, PUC-Rio"), ("NOCTALIA", "Noctalia"), ("LOGOS", "LobeHub")] {
            #expect(files.contains { $0.lastPathComponent.hasPrefix(word) } && said.contains(holder), "\(holder)")
        }
        #expect(said.contains("Jonas van den Berg"))
    }
    @Test func thePicturesAreThereAndNoneIsLarge() throws {
        let picture = try #require(OwnPicture.app)
        #expect(Set(picture.representations.map(\.pixelsWide)).isSuperset(of: [32, 64, 128, 256, 512, 1024]))
        for one in ["kalon"] + AboutPage.family.map(\.mark) {
            #expect(try #require(OwnPicture.mark(one)).isTemplate, "\(one)")
            let file = OwnPicture.folder.appendingPathComponent("marks/\(one).pdf")
            #expect(try #require(file.resourceValues(forKeys: [.fileSizeKey]).fileSize) < 10_000)
        }
    }
    /// The words once stayed dark when the window behind them turned dark.
    @Test func anOpenPageTakesTheColoursOfANewTheme() throws {
        final class Theme: ObservableObject { @Published var times = 0 }
        struct Window: View {
            @ObservedObject var theme: Theme
            var body: some View { AboutPage(eink: false, skin: Skin.version).tag(theme.times) }
        }
        func brightest(_ view: NSView) throws -> CGFloat {
            view.layoutSubtreeIfNeeded()
            let map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: map)
            var most: CGFloat = 0
            // The rows below the picture: nothing there but words.
            for x in stride(from: map.pixelsWide * 3 / 4, to: map.pixelsWide, by: 3) {
                for y in stride(from: map.pixelsHigh / 2, to: map.pixelsHigh, by: 3) {
                    guard let c = map.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.9 else { continue }
                    most = max(most, min(c.redComponent, c.greenComponent, c.blueComponent))
                }
            }
            return most
        }
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        Skin.use(try Home().config("[theme]\nmode = \"light\"\n"))
        let theme = Theme()
        let view = NSHostingView(rootView: Window(theme: theme).frame(width: 760, height: 640))
        view.frame = NSRect(x: 0, y: 0, width: 760, height: 640)
        #expect(try brightest(view) < 0.5)
        Skin.use(try Home().config("[theme]\nmode = \"dark\"\n"))
        theme.times += 1
        #expect(try brightest(view) > 0.65)
    }
    /// With e-ink on, the picture has no more colour than the page around it.
    @Test func onAPageOfInkThePictureIsInkToo() throws {
        func colour(_ picture: NSImage) throws -> CGFloat {
            let map = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            var most: CGFloat = 0
            for x in stride(from: 0, to: map.pixelsWide, by: 23) {
                for y in stride(from: 0, to: map.pixelsHigh, by: 23) {
                    guard let c = map.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.9 else { continue }
                    most = max(most, max(c.redComponent, c.greenComponent, c.blueComponent) - min(c.redComponent, c.greenComponent, c.blueComponent))
                }
            }
            return most
        }
        #expect(try colour(#require(OwnPicture.printed)) < 0.12)
        #expect(try colour(#require(OwnPicture.app)) > 0.4)
    }
    /// Both apps are packed with the icon, and the settings app also with the marks.
    @Test func bothAppsArePackedWithTheIcon() throws {
        let script = try String(contentsOf: Project.folder.appendingPathComponent("build.sh"), encoding: .utf8)
        #expect(script.contains("<key>CFBundleIconFile</key><string>AppIcon</string>"))
        #expect(script.contains("Resources/AppIcon.icns") && script.contains("Resources/marks"))
    }
}
