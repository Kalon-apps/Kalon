import Foundation
import Testing

@testable import Kalon

/// The bar was called dbar while it was tried out, and Galene and Thyra began as other programs. Nothing of that may come back,
/// in a file or in the name of one. The same goes for the folder prototype, in which everything lay.
@Suite struct OldName {
    /// Where an old name stays, and why.
    private static let allowed = [
        "dbar-prototype-feedback.md": "the owner's notes from that time",
        "dbar-round-3-preview.png": "the picture those notes speak of",
        ".gitignore": "an older checkout still has personal settings in that folder",
        "release-todo.md": "speaks of whose work Galene and Thyra are based on",
        "Sources/Kalon/System/WindowManager.swift": "OmniWM may be the window manager that is running",
        "Sources/Kalon/System/Workspaces.swift": "says why both are asked in the same way",
        "Tests/KalonTests/RoomTests.swift": "the test of that",
        "Sources/Kalon/Actions/Actions.swift": "an earlier action that may still stand in a settings file",
        "Tests/KalonTests/LauncherAppTests.swift": "the test of that",
        "Tests/KalonTests/OldNameTests.swift": "this list",
    ]
    private static let root = Project.folder
    /// Not "SavedBars", which only looks like it.
    private static func isIn(_ text: String) -> Bool { text.range(of: old, options: .regularExpression) != nil }
    private static let old = "dbar|DBAR|D[Bb]ar|(?i:omniwm|stillwm|raymarch|prototype/)"
    /// What belongs to the project: all that git knows, new files too, and nothing that was built or downloaded.
    private static func files() throws -> [String] {
        let git = Process()
        let said = Pipe()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = ["-C", root.path, "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
        git.standardOutput = said
        try git.run()
        let list = said.fileHandleForReading.readDataToEndOfFile()
        git.waitUntilExit()
        return String(decoding: list, as: UTF8.self).split(separator: "\0").map(String.init).filter {
            FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
        }
    }

    @Test func isOnlyLeftWhereItMustBe() throws {
        let files = try Self.files()
        #expect(files.count > 300)
        var found = files.filter { Self.isIn($0) && Self.allowed[$0] == nil }.map { $0 + " (its own name)" }
        for file in files where Self.allowed[file] == nil {
            // A picture is no text.
            guard let text = try? String(contentsOf: Self.root.appendingPathComponent(file), encoding: .utf8), Self.isIn(text) else { continue }
            for (index, line) in text.components(separatedBy: "\n").enumerated() where Self.isIn(line) {
                found.append("\(file):\(index + 1): \(line.trimmingCharacters(in: .whitespaces).prefix(100))")
            }
        }
        #expect(found.isEmpty, "\(found.count) places still have the old name:\n\(found.prefix(40).joined(separator: "\n"))")
    }
    @Test func everyExceptionIsStillNeeded() throws {
        let files = try Set(Self.files())
        let unneeded = Self.allowed.keys.filter { file in
            guard files.contains(file) else { return true }
            let text = (try? String(contentsOf: Self.root.appendingPathComponent(file), encoding: .utf8)) ?? ""
            return !Self.isIn(file) && !Self.isIn(text)
        }
        #expect(unneeded.isEmpty, "\(unneeded)")
    }
}
