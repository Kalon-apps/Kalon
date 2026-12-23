import AppKit

// `kalon shrink [SIZE] [FILE…]`: makes smaller copies of pictures and videos, and copies them, ready to paste.
// Without a file it takes what was copied. A program of its own, because the parts of macOS that know about video are large,
// and the bar should not carry them around.
signal(SIGPIPE, SIG_IGN)

/// Most chats and mail programs take this much.
var size = 10.0
var files: [URL] = []
for word in CommandLine.arguments.dropFirst().map({ $0.trimmingCharacters(in: .whitespaces) }) where !word.isEmpty {
    if let asked = megabytes(word) { size = asked } else { files.append(URL(fileURLWithPath: (word as NSString).expandingTildeInPath)) }
}
let limit = Int(size * 1_000_000)

/// Tests bring one of their own, so that nobody's clipboard is touched.
let board = ProcessInfo.processInfo.environment["KALON_CLIPBOARD"].map { NSPasteboard(name: .init($0)) } ?? .general
if files.isEmpty { files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
if files.isEmpty, let picture = board.data(forType: .png) ?? board.data(forType: .tiff) {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("Picture.png")
    if (try? picture.write(to: file)) != nil { files = [file] }
}
guard !files.isEmpty else {
    print("Copy a picture or a video first, then run this again.")
    exit(1)
}

var made: [URL] = []
var said: [String] = []
for file in files {
    let name = "“\(file.lastPathComponent)”"
    do {
        let before = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard before > limit else {
            said.append("\(name) is only \(shown(before)) already. Type a smaller size, such as 1 MB.")
            continue
        }
        let result: URL
        if let picture = Picture(file) { result = try picture.shrink(to: limit) } else { result = try await Video.shrink(file, to: limit) }
        made.append(result)
        said.append("\(name): \(shown(before)) → \(shown(try result.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0))")
    } catch { said.append("\(name): \(error.localizedDescription)") }
}
if !made.isEmpty {
    board.clearContents()
    board.writeObjects(made as [NSURL])
    said.append(made.count == 1 ? "The small copy is ready to paste." : "The small copies are ready to paste.")
}
print(said.joined(separator: "\n"))
exit(made.isEmpty ? 1 : 0)
