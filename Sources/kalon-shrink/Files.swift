import Foundation

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ what: String) { errorDescription = what }
}

/// "5", "5 MB", "0.5mb" or "500 kb".
func megabytes(_ text: String) -> Double? {
    let parts = text.lowercased().split(separator: " ").joined()
    let kilo = parts.hasSuffix("kb")
    guard let number = Double(parts.replacingOccurrences(of: "[mk]b?$", with: "", options: .regularExpression)), number > 0, number < 100_000 else {
        return nil
    }
    return kilo ? number / 1000 : number
}
func shown(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }

/// "holiday small.jpg" beside "holiday.png". Never one that is already there.
func newFile(for file: URL, _ kind: String) throws -> URL {
    let folder = file.deletingLastPathComponent()
    let name = file.deletingPathExtension().lastPathComponent
    guard FileManager.default.isWritableFile(atPath: folder.path) else { throw Problem("There is no permission to save beside it.") }
    for number in 1...999 {
        let new = folder.appendingPathComponent("\(name) small\(number == 1 ? "" : " \(number)").\(kind)")
        if !FileManager.default.fileExists(atPath: new.path) { return new }
    }
    throw Problem("There are too many small copies of it already.")
}
