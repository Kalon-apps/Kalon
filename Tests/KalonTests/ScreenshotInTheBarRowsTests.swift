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
            static func load(_ rows: [Table], _ files: [String: String] = [:]) { FeedModel.shared.load(JSON.data(rows)!, trusted: false, files: files) }
            func show(_ rows: [Table], _ files: [String: String] = [:]) {
                Self.load(rows, files)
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

        // MARK: dragging the picture out
        /// Presses on the middle of the picture, moves this far and lets go. What a drag would carry is kept, and none begins: a real one
        /// would follow the pointer of whoever sits at this Mac.
        private func drag(_ stand: Stand, by way: CGFloat = 40, _ then: (DragArea.Area, [NSDraggingItem]) -> Void = { _, _ in }) -> Bool {
            var carried: (DragArea.Area, [NSDraggingItem])?
            let real = DragArea.begin
            DragArea.begin = { area, items, _ in carried = (area, items) }
            defer { DragArea.begin = real }
            let middle = NSPoint(x: stand.view.bounds.midX, y: stand.view.bounds.midY)
            func event(_ kind: NSEvent.EventType, _ x: CGFloat) -> NSEvent {
                NSEvent.mouseEvent(
                    with: kind, location: stand.view.convert(NSPoint(x: middle.x + x, y: middle.y), to: nil), modifierFlags: [], timestamp: 0,
                    windowNumber: stand.view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            guard let below = stand.view.hitTest(stand.view.convert(middle, to: stand.view.superview)) as? DragArea.Area else { return false }
            below.mouseDown(with: event(.leftMouseDown, 0))
            below.mouseDragged(with: event(.leftMouseDragged, way))
            if let (area, items) = carried {
                then(area, items)
                area.ended(.copy)
            } else {
                below.mouseUp(with: event(.leftMouseUp, way))
            }
            return carried != nil
        }
        /// What another program would find, on a clipboard of its own.
        private func carried(_ items: [NSDraggingItem], _ look: (NSPasteboard) -> Void) {
            let board = NSPasteboard(name: .init("kalon-test-\(UUID().uuidString)"))
            defer { board.releaseGlobally() }
            board.clearContents()
            board.writeObjects(items.compactMap { $0.item as? NSPasteboardWriting })
            look(board)
        }
        private func dragged(_ what: String, name: String = "last-shot.png") -> Table {
            ["type": "picture", "name": name, "action": "send.big", "text": "Last screenshot", "drag": what]
        }
        /// The real one, somewhere else, larger than the small picture.
        private func real(_ name: String = "Screenshot 2026-12-27 at 20.40.11.png") throws -> URL {
            home.write("", to: "unused")
            let file = home.folder.appendingPathComponent(name)
            try picture(.blue, 1200, 700).write(to: file)
            return file
        }

        @Test func aDragHandsOverTheRealFileAndOnlyToCopy() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            let file = try real()
            let stand = try Stand([], home, notes)
            defer { stand.end() }
            stand.show([dragged("shot")], ["shot": file.path])
            let began = drag(stand) { area, items in
                #expect(items.count == 1 && area.look.allowed == .copy, "Finder may not move it either")
                #expect(DragArea.busy === area, "the panel stays")
                carried(items) { board in
                    #expect((board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) == [file])
                    #expect(board.types?.contains(.png) == true && board.data(forType: .png) == (try? Data(contentsOf: file)), "for editors that take no files")
                    #expect(!HeldFiles.canTake(board), "the shelf at the notch does not open")
                }
                let size = items.first?.draggingFrame.size ?? .zero
                #expect(max(size.width, size.height) <= 160 && abs(size.width / size.height - 1.6) < 0.05, "the picture itself hangs at the pointer: \(size)")
            }
            #expect(began && notes.said.isEmpty, "and nothing is opened")
            #expect(DragArea.busy == nil && FileManager.default.fileExists(atPath: file.path))
        }
        /// The picture is only read when somebody asks for it, so a drag of a large one is light.
        @Test func thePictureIsReadWhenItIsAskedFor() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            let file = try real()
            let stand = try Stand([], home, notes)
            defer { stand.end() }
            stand.show([dragged("shot")], ["shot": file.path])
            let began = drag(stand) { _, items in
                carried(items) { board in
                    try? Data("later".utf8).write(to: file)
                    #expect(board.data(forType: .png) == Data("later".utf8))
                }
            }
            #expect(began)
        }
        @Test func aClickStillOpensIt() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            let stand = try Stand([], home, notes)
            defer { stand.end() }
            stand.show([dragged("shot")], ["shot": try real().path])
            #expect(!drag(stand, by: 0) && notes.said == ["send big to test-shots"])
            #expect(!drag(stand, by: 3) && notes.said.count == 2, "a hand that trembles clicks")
            #expect(!drag(stand, by: 0) && stand.button("Last screenshot")?.accessibilityPerformPress() == true && notes.said.count == 4)
        }
        /// The panel must not go from under what is dragged out of it: closing waits, and Escape belongs to macOS meanwhile.
        @Test func whatWaitsForTheDragIsDoneOnceAfterIt() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            let stand = try Stand([], home, notes)
            defer { stand.end() }
            stand.show([dragged("shot")], ["shot": try real().path])
            var heard: [Bool] = [], closed = 0
            let before = DragArea.changed
            DragArea.changed = { heard.append($0) }
            defer { DragArea.changed = before }
            let began = drag(stand) { _, _ in
                stand.show([])  // the picture goes, and the drag is still known
                DragArea.then = { closed += 1 }
                #expect(DragArea.busy != nil && heard == [true] && closed == 0)
            }
            #expect(began && heard == [true, false] && closed == 1 && DragArea.then == nil)
        }
        @Test func aFilmIsAFileOnly() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red), "last-film.png")
            home.write("a film", to: "Recording 1.mov")
            let film = home.folder.appendingPathComponent("Recording 1.mov")
            let stand = try Stand([], home, notes)
            defer { stand.end() }
            stand.show([dragged("film", name: "last-film.png")], ["film": film.path, "shot": try real().path])
            let began = drag(stand) { _, items in
                carried(items) { board in
                    #expect((board.readObjects(forClasses: [NSURL.self]) as? [URL]) == [film] && board.types?.contains(.png) == false)
                }
            }
            #expect(began)
        }
        /// Then the small picture is not handed over in its place, and the panel says why nothing happens.
        @Test func oneThatIsGoneIsSaidSo() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            let file = try real()
            let stand = try Stand([], home, notes)
            defer { stand.end() }
            stand.show([dragged("shot")], ["shot": file.path])
            let words = "It was moved or deleted."
            #expect(stand.find(words, .staticText) == nil)
            let elsewhere = home.folder.appendingPathComponent("elsewhere.png")
            try FileManager.default.moveItem(at: file, to: elsewhere)
            #expect(!drag(stand) && DragArea.busy == nil)
            stand.settle()
            #expect(stand.find(words, .staticText) != nil && notes.said.isEmpty)
            // An extension could put these in place of a file in its folder.
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: elsewhere)
            #expect(!drag(stand), "a link")
            try FileManager.default.removeItem(at: file)
            try FileManager.default.linkItem(at: elsewhere, to: file)
            #expect(!drag(stand), "a second name")
            try FileManager.default.removeItem(at: elsewhere)
            #expect(drag(stand), "and when it is back it can be dragged")
            stand.settle()
            #expect(stand.find(words, .staticText) == nil)
        }
        /// A row says "shot", "film" or "picture", and never where a file is.
        @Test func onlyWhatTheBarNamedOrThePictureItself() throws {
            defer { try? FileManager.default.removeItem(at: data) }
            try put(picture(.red))
            let file = try real()
            let stand = try Stand([], home, notes)
            defer { stand.end() }
            for what in ["shot", "film", file.path, "../" + file.lastPathComponent, ""] {
                stand.show([dragged(what)])
                #expect(!drag(stand), "\(what)")
            }
            stand.show([dragged(file.path)], ["shot": file.path])
            #expect(!drag(stand))
            stand.show([row], ["shot": file.path])
            #expect(!drag(stand), "a row that says nothing of dragging is as before")
            stand.show([dragged("picture")])
            let began = drag(stand) { _, items in
                carried(items) { #expect(($0.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.path == data.appendingPathComponent("last-shot.png").path) }
            }
            #expect(began)
        }
    }
}
