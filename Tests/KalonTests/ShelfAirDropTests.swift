import AppKit
import Testing

@testable import Kalon

extension UsingTheHomeFolder.FilesAtTheNotch {
    /// Answers in macOS's place: no test opens the real AirDrop window or brings anything to the front.
    private final class MadeAirDrop {
        var asked: [[URL]] = [], shown: [[URL]] = [], fronted = 0, yes = true
        private let before = (AirDrop.can, AirDrop.perform, AirDrop.front)
        init() {
            AirDrop.can = { [unowned self] in
                asked.append($0)
                return yes
            }
            AirDrop.perform = { [unowned self] in shown.append($1) }
            AirDrop.front = { [unowned self] in fronted += 1 }
        }
        func restore() { (AirDrop.can, AirDrop.perform, AirDrop.front) = before }
    }
    private func promised() -> NSPasteboard {
        board { $0.setData(Data(), forType: .init(NSFilePromiseReceiver.readableDraggedTypes[0])) }
    }

    /// The panel program ends when AirDrop is not busy, which would take a window that is still open with it.
    @Test func aSecondWindowKeepsItBusyWhenTheFirstIsDone() throws {
        let air = MadeAirDrop()
        var services: [NSSharingService] = [], ends = 0
        AirDrop.perform = { service, _ in services.append(service) }
        defer {
            air.restore()
            done()
        }
        let drop = AirDrop()
        drop.send([home.file.path]) { ends += 1 }
        drop.send([home.file.path]) { ends += 1 }
        try #require(services.count == 2)
        drop.sharingService(services[0], didShareItems: [])
        #expect(drop.busy && ends == 0)
        drop.sharingService(services[1], didFailToShareItems: [], error: CocoaError(.userCancelled))
        #expect(!drop.busy && ends == 1)
    }

    /// macOS holds on to its delegate only weakly, and nobody says that it keeps the service itself. One that is gone never says that it is done.
    @Test func theOneThatIsOpenIsKept() {
        let air = MadeAirDrop()
        defer {
            air.restore()
            done()
        }
        weak var service: NSSharingService?
        AirDrop.perform = { made, _ in service = made }
        let drop = AirDrop()
        autoreleasepool { drop.send([home.file.path]) {} }
        #expect(service != nil && drop.busy)
        autoreleasepool { if let service { drop.sharingService(service, didShareItems: []) } }
        #expect(service == nil && !drop.busy)
    }

    @Test func theFieldIsThereOnlyForWhatAirDropCanTake() throws {
        let air = MadeAirDrop()
        defer {
            air.restore()
            done()
        }
        let file = board { $0.writeObjects([home.file as NSURL]) }, on = try home.config("")
        #expect(AirDrop.offered(file, on), "it is on unless switched off")
        #expect(air.asked == [[home.file]])
        #expect(AirDrop.offered(promised(), on), "what is promised is a file")
        #expect(!AirDrop.offered(board { $0.setString("words", forType: .string) }, on))
        #expect(!AirDrop.offered(board { $0.setString("https://example.com", forType: .URL) }, on))
        air.yes = false
        #expect(!AirDrop.offered(file, on))
        air.asked = []
        #expect(!AirDrop.offered(file, try home.config("[shelf]\nairdrop = false\n")) && air.asked.isEmpty)
    }

    @Test func theShelfsOwnFieldStaysWhereItWas() {
        let notch = NSRect(x: 600, y: 950, width: 200, height: 32)
        let without = Pocket.frame(notch, airDrop: false), with = Pocket.frame(notch, airDrop: true)
        func onScreen(_ frame: NSRect, _ field: NSRect) -> NSRect { field.offsetBy(dx: frame.minX, dy: frame.minY) }
        let plain = Pocket.fields(width: without.width, airDrop: false), both = Pocket.fields(width: with.width, airDrop: true)
        #expect(without == NSRect(x: 535, y: 888, width: 330, height: 94) && plain.airDrop == nil, "as before")
        #expect(onScreen(without, plain.keep) == onScreen(with, both.keep))
        let beside = both.airDrop ?? .zero
        #expect(beside.minX > both.keep.maxX && beside.maxX <= with.width - 20 && beside.width < both.keep.width / 2)
    }

    @Test func eachFieldDoesItsOwn() throws {
        let air = MadeAirDrop()
        defer {
            air.restore()
            done()
        }
        let theme = Theme(config: try home.config(""))
        var kept: [[String]] = [], sent: [[String]] = [], dropped = 0
        let pocket = Pocket(theme, airDrop: true, { kept.append($0) }, send: { sent.append($0) }, dropped: { dropped += 1 })
        pocket.frame = NSRect(x: 0, y: 0, width: 430, height: 94)
        let carried = board { $0.writeObjects([home.file as NSURL]) }, fields = Pocket.fields(width: 430, airDrop: true)
        func letGo(_ spot: NSPoint) -> Pocket.Field? {
            let drag = MadeDrag(carried, at: spot)
            _ = pocket.draggingEntered(drag)
            _ = pocket.draggingUpdated(drag)
            let over = pocket.over
            #expect(pocket.performDragOperation(drag))
            return over
        }
        let keepSpot = NSPoint(x: fields.keep.midX, y: fields.keep.midY), airSpot = NSPoint(x: fields.airDrop!.midX, y: fields.airDrop!.midY)
        #expect(letGo(keepSpot) == .keep)
        #expect(kept == [[home.file.path]] && sent.isEmpty)
        #expect(letGo(airSpot) == .airDrop)
        #expect(kept.count == 1 && sent == [[home.file.path]] && dropped == 2)
        // Anywhere else in the pocket is the shelf.
        #expect(letGo(NSPoint(x: fields.airDrop!.midX, y: 80)) == .keep && letGo(NSPoint(x: 3, y: 3)) == .keep)
        pocket.draggingExited(nil)
        #expect(pocket.over == nil)
    }

    @Test func promisedFilesArriveBeforeAirDropHasThem() {
        let told = Told()
        defer {
            told.restore()
            done()
        }
        var sent: [[String]] = []
        let mail = MadePromise("scan.pdf"), photos = MadePromise("one.jpg", "two.jpg")
        AirDrop.gather([mail, photos], into: home.folder) { sent.append($0.map { URL(fileURLWithPath: $0).lastPathComponent }) }
        photos.arrive("one.jpg")
        mail.fail("scan.pdf")
        #expect(sent.isEmpty && told.said == ["Not sent with AirDrop: “scan.pdf” did not arrive."])
        photos.arrive("two.jpg")
        #expect(sent == [["one.jpg", "two.jpg"]])
        #expect(held.paths.isEmpty, "what is sent does not land on the shelf")
        sent = []
        let lost = MadePromise("x")
        AirDrop.gather([lost], into: home.folder) { sent.append($0) }
        lost.fail("x")
        #expect(sent.isEmpty, "nothing to send")
    }

    @Test func theWindowComesToTheFrontAndKeepsItsProgramAwake() {
        let air = MadeAirDrop(), told = Told()
        defer {
            air.restore()
            told.restore()
            done()
        }
        var ended = 0
        AirDrop.shared.send([home.file.path]) { ended += 1 }
        #expect(air.shown == [[home.file]] && air.fronted == 1 && AirDrop.shared.busy && ended == 0)
        AirDrop.shared.sharingService(NSSharingService(named: .sendViaAirDrop)!, didFailToShareItems: [], error: CocoaError(.userCancelled))
        #expect(!AirDrop.shared.busy && ended == 1)
        var handed: [[String]] = []
        AirDrop.hand(["/a"]) { handed.append($0) }
        air.yes = false
        AirDrop.hand(["/b"]) { handed.append($0) }
        #expect(handed == [["/a"]] && told.said == ["Not sent with AirDrop: AirDrop cannot take this."])
        told.said = []
        AirDrop.shared.send([home.file.path]) { ended += 1 }
        #expect(air.shown.count == 1 && !AirDrop.shared.busy && ended == 2)
        #expect(told.said.isEmpty)
    }

    @Test func theBarHandsTheFilesToThePanelProgram() async throws {
        defer { done() }
        let log = home.folder.appendingPathComponent("heard")
        let client = PanelClient { .init(program: "/bin/sh", arguments: ["-c", "exec cat > \"$0\"", log.path]) }
        defer { client.quit() }
        client.airDrop(["/a", "/b"])
        #expect(await wait(10) { (try? String(contentsOf: log, encoding: .utf8))?.contains("\n") == true })
        let line = try String(contentsOf: log, encoding: .utf8).split(separator: "\n").first.map { Data($0.utf8) }
        guard case .airDrop(let paths)? = line.flatMap({ Wire.read(PanelOrder.self, $0) }) else {
            Issue.record("the panel program was told something else")
            return
        }
        #expect(paths == ["/a", "/b"])
    }
}
