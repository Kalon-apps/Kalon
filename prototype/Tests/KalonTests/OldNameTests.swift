import Foundation
import Testing

@testable import Kalon

/// The bar was called dbar while it was tried out. Nothing of that may come back, in a file or in the name of one.
@Suite struct OldName {
    /// Where it stays, and why.
    private static let allowed = [
        "dbar-prototype-feedback.md": "the owner's notes from that time",
        "dbar-round-3-preview.png": "the picture those notes speak of",
        "prototype/Tests/KalonTests/OldNameTests.swift": "this list",
    ]
    private static let root = Project.folder.deletingLastPathComponent()
    /// Not "SavedBars", which only looks like it.
    private static func isIn(_ text: String) -> Bool { text.range(of: "dbar|DBAR|D[Bb]ar", options: .regularExpression) != nil }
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
        #expect(Self.allowed.keys.filter { !files.contains($0) }.isEmpty)
    }
}
