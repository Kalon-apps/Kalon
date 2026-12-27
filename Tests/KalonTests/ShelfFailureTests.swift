import AppKit
import Testing

@testable import Kalon

/// A promised file, such as an attachment of a mail, that arrives when the test says so.
final class MadePromise: NSFilePromiseReceiver {
    private let names: [String]
    private var called = false, answer: ((URL, (any Error)?) -> Void)?, folder = URL(fileURLWithPath: "/")
    init(_ names: String...) {
        self.names = names
        super.init()
    }
    required init?(pasteboardPropertyList _: Any, ofType _: NSPasteboard.PasteboardType) { nil }
    override var fileNames: [String] { called ? names : [] }  // macOS knows them only once asked
    override func receivePromisedFiles(
        atDestination folder: URL, options _: [AnyHashable: Any] = [:], operationQueue _: OperationQueue, reader: @escaping (URL, (any Error)?) -> Void
    ) {
        (called, answer, self.folder) = (true, reader, folder)
    }
    func arrive(_ name: String) {
        try? Data("x".utf8).write(to: folder.appendingPathComponent(name))
        answer?(folder.appendingPathComponent(name), nil)
    }
    func fail(_ name: String) { answer?(folder.appendingPathComponent(name), CocoaError(.fileReadUnknown)) }
}

extension UsingTheHomeFolder.FilesAtTheNotch {
    /// What is told instead of a notification.
    private final class Told {
        var said: [String] = []
        private let before = (HeldFiles.shared.told, HeldFiles.patience)
        init() { HeldFiles.shared.told = { [weak self] in self?.said.append("\($0): \($1)") } }
        func restore() { (HeldFiles.shared.told, HeldFiles.patience) = before }
    }

    @Test func aPromisedFileThatFailsIsNamed() {
        let told = Told()
        defer {
            told.restore()
            done()
        }
        var got: [String] = []
        let mail = MadePromise("scan.pdf"), photos = MadePromise("one.jpg", "two.jpg")
        HeldFiles.receive([mail, photos], into: home.folder) { got.append(URL(fileURLWithPath: $0).lastPathComponent) }
        photos.arrive("one.jpg")
        mail.fail("scan.pdf")
        #expect(got == ["one.jpg"] && told.said == ["Not put on the shelf: “scan.pdf” did not arrive."])
        photos.arrive("two.jpg")  // late, and after another one failed
        #expect(got == ["one.jpg", "two.jpg"] && told.said.count == 1)
    }
    @Test func aPromisedFileThatNeverComesIsSaidOnceAndStillTakenIfItComes() async {
        let told = Told()
        defer {
            told.restore()
            done()
        }
        HeldFiles.patience = 0.2
        var got: [String] = []
        let answered = MadePromise("a.txt"), silent = MadePromise("big.zip"), unnamed = MadePromise()
        HeldFiles.receive([answered], into: home.folder) { got.append($0) }
        answered.arrive("a.txt")
        HeldFiles.receive([silent], into: home.folder) { got.append($0) }
        HeldFiles.receive([unnamed], into: home.folder) { got.append($0) }
        #expect(await wait(3) { told.said.count == 2 })
        try? await Task.sleep(for: .milliseconds(300))
        #expect(
            told.said.sorted() == [
                "Still waiting: A dropped file has not arrived yet.", "Still waiting: “big.zip” has not arrived yet.",
            ])
        silent.arrive("big.zip")
        #expect(got.count == 2 && told.said.count == 2)
    }
    @Test(arguments: [(NSPasteboard.PasteboardType.string, "text"), (.URL, "link"), (.png, "picture")])
    func whatCannotBeSavedIsSaid(_ type: NSPasteboard.PasteboardType, _ kind: String) {
        let told = Told()
        defer {
            told.restore()
            done()
        }
        // A file where the folder for saved copies belongs, so nothing can be written there.
        home.write("", to: "Library/Application Support/Kalon/held")
        var got: [String] = []
        let taken = HeldFiles.take(board { $0.setData(Data("https://example.com/a".utf8), forType: type) }) { got += $0 }
        #expect(!taken && got.isEmpty && told.said == ["Not put on the shelf: The \(kind) could not be saved."])
    }
}
