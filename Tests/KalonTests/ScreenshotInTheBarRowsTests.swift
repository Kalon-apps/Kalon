import SwiftUI
import Testing

@testable import Kalon

private typealias Table = [String: Any]  // SwiftUI has a Table too

/// What SwiftUI has for VoiceOver. Its elements know these words, but not by the name of AppKit's protocol.
@objc private protocol Spoken {
    func accessibilityLabel() -> String?
    func accessibilityValue() -> Any?
    func accessibilityRole() -> String?
    func accessibilityFrame() -> NSRect
    func isAccessibilitySelected() -> Bool
    func accessibilityPerformPress() -> Bool
    func accessibilityChildren() -> [Any]?
}

/// The data folder of an extension is in the home folder, so these take turns with the tests that move it.
extension UsingTheHomeFolder {
    /// Two kinds of rows an extension can ask for: a choice among a few, as tabs or behind words, and a picture. No window is shown.
    @Suite(.serialized) @MainActor struct TabsAndPicturesInAPanel {
        private let home = Home(), notes = Notebook()

        /// The panel as the panel program draws it, and what VoiceOver finds in it.
        @MainActor private final class Stand {
            let view: NSView
            /// Never put on the screen.
            private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 400), styleMask: .borderless, backing: .buffered, defer: true)
            private let before = (Skin.config, Bridges.current)
            init(_ rows: [Table], _ home: Home, _ notes: Notebook, dark: Bool = false) throws {
                Skin.use(try home.config("[theme]\nmode = \"\(dark ? "dark" : "light")\"\n"))
                Bridges.current = notes
                Stand.load(rows)
                view = NSHostingView(rootView: FeedPanel.Details(widget: "test-shots").frame(width: 300).font(face(13)).foregroundStyle(ink("on_surface")))
                window.isReleasedWhenClosed = false
                window.contentView = view
                Stand.listen(true)
                settle()
            }
            /// SwiftUI prepares nothing for VoiceOver until somebody listens.
            private static func listen(_ on: Bool) {
                NSApplication.shared.perform(Selector(("accessibilitySetValue:forAttribute:")), with: on as NSNumber, with: "AXEnhancedUserInterface")
            }
            static func load(_ rows: [Table]) { FeedModel.shared.load(JSON.data(rows)!, trusted: false) }
            func show(_ rows: [Table]) {
                Self.load(rows)
                settle()
            }
            func settle() {
                RunLoop.main.run(until: Date())
                view.frame = NSRect(origin: .zero, size: view.fittingSize)
                view.layoutSubtreeIfNeeded()
            }
            func end() {
                Stand.listen(false)
                Bridges.current = before.1
                if let config = before.0 { Skin.use(config) }
            }
            private var spoken: [Spoken] {
                func below(_ one: Spoken) -> [Spoken] {
                    [one] + (one.accessibilityChildren() ?? []).flatMap { below(unsafeBitCast($0 as AnyObject, to: Spoken.self)) }
                }
                return below(unsafeBitCast(view, to: Spoken.self))
            }
            func find(_ label: String, _ role: NSAccessibility.Role) -> Spoken? {
                spoken.first {
                    $0.accessibilityRole() == role.rawValue && (role == .staticText ? $0.accessibilityValue() as? String : $0.accessibilityLabel()) == label
                }
            }
            func button(_ label: String) -> Spoken? { find(label, .button) }
            /// The color in the middle of the view.
            var middle: NSColor? {
                let map = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: map)
                return map.colorAt(x: map.pixelsWide / 2, y: map.pixelsHigh / 2)
            }
        }
        private func tabs(_ value: String, action: String = "send.tab") -> Table {
            [
                "type": "choice", "value": value, "action": action,
                "items": [
                    ["text": "Screenshot", "icon": "camera.viewfinder", "choice": "shot"] as Table,
                    ["text": "Record", "icon": "record.circle", "choice": "film"],
                ],
            ]
        }

        // MARK: a choice
        @Test func aPressSendsTheChoiceWithTheAction() throws {
            let stand = try Stand([tabs("shot")], home, notes)
            defer { stand.end() }
            let (shot, film) = (try #require(stand.button("Screenshot")), try #require(stand.button("Record")))
            #expect(shot.isAccessibilitySelected() && !film.isAccessibilitySelected(), "VoiceOver says which one is chosen")
            #expect(film.accessibilityPerformPress())
            #expect(notes.said == ["send tab to test-shots"] && notes.values == [.text("film")])
            stand.settle()
            #expect(stand.button("Record")?.isAccessibilitySelected() == true, "it shows what was asked for, before the extension answers")
            #expect(stand.button("Record")?.accessibilityPerformPress() == true && notes.said.count == 1, "the chosen one has nothing to do")
            stand.show([tabs("film")])
            stand.show([tabs("shot")])
            #expect(stand.button("Screenshot")?.isAccessibilitySelected() == true, "from then on the extension decides")
        }
        @Test func onlyWhatCanBeChosenIsShown() {
            func items(_ row: Table) -> [String] { FeedChoice.items(row).map(\.choice) }
            let many = (1...7).map { ["text": "\($0)", "choice": "\($0)"] }
            #expect(items(["items": many]) == ["1", "2", "3", "4", "5"])
            #expect(
                items(["items": [["text": "a"], ["choice": "b"], ["icon": "gear", "choice": "c"], ["text": "d", "choice": "d"]]]) == ["d"],
                "each needs a name and a choice")
            #expect(items([:]).isEmpty && items(["items": "x"]).isEmpty)
        }
        /// Its words begin where those of a switch above it do.
        @Test func aChoiceHasItsIconWhereASwitchHasIt() throws {
            func left(_ row: Table) throws -> CGFloat {
                let stand = try Stand([row], home, notes)
                defer { stand.end() }
                return try #require(stand.find("Delay", .staticText)).accessibilityFrame().minX
            }
            let items: [Table] = [["text": "None", "choice": "none"], ["text": "10 s", "choice": "10 seconds"]]
            let (with, without) = (
                try left(["type": "choice", "text": "Delay", "icon": "timer", "items": items]), try left(["type": "choice", "text": "Delay", "items": items])
            )
            #expect(with - without == 29)
            #expect(try left(["type": "switch", "text": "Delay", "icon": "timer"]) == with)
        }
        @Test func tabsFillTheWidthAndWordsStandAtTheLeft() throws {
            func widths(_ row: Table) throws -> [CGFloat] {
                let stand = try Stand([row], home, notes)
                defer { stand.end() }
                return ["None", "10 s"].compactMap { stand.button($0)?.accessibilityFrame().width }
            }
            let items: [Table] = [["text": "None", "choice": "none"], ["text": "10 s", "choice": "10 seconds"]]
            let wide = try widths(["type": "choice", "items": items, "value": "none"])
            let small = try widths(["type": "choice", "text": "Delay", "items": items, "value": "none"])
            #expect(wide.count == 2 && wide[0] == wide[1] && wide[0] > 120, "\(wide)")
            #expect(small.count == 2 && small[0] < 80, "\(small)")
        }

        // MARK: a picture
        private var data: URL { Extension.data(of: "test-shots") }
        private func picture(_ color: NSColor, _ width: Int = 560, _ height: Int = 350, _ type: NSBitmapImageRep.FileType = .png) -> Data {
            let map = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
            color.setFill()
            NSRect(x: 0, y: 0, width: width, height: height).fill()
            NSGraphicsContext.restoreGraphicsState()
            return map.representation(using: type, properties: [:])!
        }
        private func put(_ bytes: Data, _ name: String = "last-shot.png") throws {
            try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
            try bytes.write(to: data.appendingPathComponent(name))
        }
        private let row: Table = ["type": "picture", "name": "last-shot.png", "action": "shot.open", "text": "Last screenshot"]

        @Test func onlyAPngInTheExtensionsOwnFolder() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            #expect(FeedPicture.File("last-shot.png", of: "test-shots") != nil)
            let files = FileManager.default
            let outside = home.folder.appendingPathComponent("outside.png")
            home.write("", to: "unused")
            try picture(.red).write(to: outside)
            try files.createSymbolicLink(at: data.appendingPathComponent("link.png"), withDestinationURL: outside)
            try files.linkItem(at: outside, to: data.appendingPathComponent("second-name.png"))
            try files.createDirectory(at: data.appendingPathComponent("folder.png"), withIntermediateDirectories: true)
            try put(picture(.red, 10, 10, .jpeg), "photo.png")
            try put(picture(.red), "photo.jpg")
            try put(Data(), "empty.png")
            #expect(mkfifo(data.appendingPathComponent("pipe.png").path, 0o600) == 0)
            for name in [
                "link.png", "second-name.png", "folder.png", "photo.png", "photo.jpg", "empty.png", "pipe.png", "gone.png", "../test-shots/last-shot.png", "",
                ".",
            ] { #expect(FeedPicture.File(name, of: "test-shots") == nil, "\(name)") }
            #expect(FeedPicture.File("last-shot.png", of: "../Kalon/test-shots") == nil && FeedPicture.File("last-shot.png", of: "test-other") == nil)
        }
        @Test func aMissingFileIsNoRow() throws {
            let words: Table = ["type": "text", "text": "Last screenshot"]
            let stand = try Stand([words], home, notes)
            defer { stand.end() }
            let alone = stand.view.frame.height
            stand.show([words, row])
            #expect(stand.view.frame.height == alone)
        }
        @Test func itFitsTheWidthAndIsNeverTooHigh() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            func size(_ width: Int, _ height: Int) throws -> CGSize {
                try put(picture(.red, width, height))
                let stand = try Stand([row], home, notes)
                defer { stand.end() }
                let button = try #require(stand.button("Last screenshot"))
                #expect(button.accessibilityFrame().width <= 300)
                return button.accessibilityFrame().size
            }
            let (wide, tall, small, mac) = (try size(560, 200), try size(300, 900), try size(60, 40), try size(560, 364))
            #expect(abs(wide.width - 300) < 1 && abs(wide.height - 300 * 200 / 560) < 1.5, "\(wide)")
            #expect(abs(tall.height - 196) < 1 && abs(tall.width - 196 / 3) < 1.5, "\(tall)")
            #expect(abs(mac.width - 300) < 1, "the screen of a MacBook fills it: \(mac)")
            #expect(abs(small.width - 60) < 1, "a small one is not blown up: \(small)")
        }
        @Test func aPressOnItDoesTheAction() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            let stand = try Stand([["type": "picture", "name": "last-shot.png", "action": "send.big", "text": "Last screenshot"]], home, notes)
            defer { stand.end() }
            #expect(stand.button("Last screenshot")?.accessibilityPerformPress() == true && notes.said == ["send big to test-shots"])
        }
        /// One that was only copied has no file to open.
        @Test func withoutAnActionItIsAPictureAndNoButton() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            let stand = try Stand([["type": "picture", "name": "last-shot.png", "text": "Last screenshot"]], home, notes)
            defer { stand.end() }
            #expect(stand.find("Last screenshot", .image) != nil && stand.button("Last screenshot") == nil)
        }
        /// A new one under the same name shows with the next word from the extension. One that is still the same is not read again.
        @Test func aNewPictureShowsAtOnce() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            func isRed(_ color: NSColor?) -> Bool { (color?.redComponent ?? 0) > 0.8 && (color?.blueComponent ?? 1) < 0.4 }
            let (red, blue) = (picture(.red), picture(.blue))
            let long = max(red.count, blue.count) + 8
            func padded(_ data: Data) -> Data { data + Data(count: long - data.count) }  // what follows the end of a PNG means nothing
            let file = data.appendingPathComponent("last-shot.png")
            let noon = Date(timeIntervalSince1970: 1_800_000_000)
            try put(padded(red))
            try FileManager.default.setAttributes([.modificationDate: noon], ofItemAtPath: file.path)
            let stand = try Stand([row], home, notes)
            defer { stand.end() }
            stand.show([row])  // SwiftUI compares from the second time on
            #expect(isRed(stand.middle))
            try put(padded(blue))
            try FileManager.default.setAttributes([.modificationDate: noon], ofItemAtPath: file.path)
            stand.show([row])
            #expect(isRed(stand.middle), "it looks the same from outside, so it was not read again")
            try FileManager.default.setAttributes([.modificationDate: noon.addingTimeInterval(1)], ofItemAtPath: file.path)
            stand.show([row])
            #expect(!isRed(stand.middle))
        }
    }
}
