import CoreGraphics
import Foundation

/// What was asked for: `kalon-record screen|region|window key=value …`. A word it does not know counts as the usual.
struct Plan {
    enum What: String { case screen, region, window }
    var what = What.screen
    /// Lines of the shorter side, or nil for the size it has.
    var lines: Int?
    var quality = "good", frames = 30, macSound = true, microphone = false, hevc = false
    /// Megabits each second. 0: by quality.
    var megabits = 0.0
    var folder = "~/Desktop", pointer = true, countdown = 0
    /// Where the last region is kept.
    var remember: String?
    /// Says on the screen that a recording starts: "outside" (another program asked) or "unseen" (no bar shows it).
    var announce: String?
    /// The program whose windows, the menu that is closing, stay out of the film's first second, or of a screenshot taken at once.
    var without: pid_t?
    /// One picture instead of a film, and what becomes of it. It is always kept somewhere.
    var shot = false, copy = true, save = true
    /// Where a small picture of what was made goes.
    var thumb: String?
    /// The folder where the last screenshot is kept when it is saved nowhere, so that it can be dragged out of the panel.
    var keep: String?

    init(_ words: [String]) {
        var delay = 0
        func seconds(_ number: Double?) -> Int { Int(min(max(number ?? 0, 0), 60)) }
        for word in words {
            let parts = word.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else {
                what = What(rawValue: word) ?? what
                continue
            }
            let value = parts[1]
            let number = Double(value).flatMap { $0.isFinite ? $0 : nil }
            switch parts[0] {
            case "resolution": lines = ["1440p": 1440, "1080p": 1080, "720p": 720][value]
            case "quality" where ["small", "good", "best"].contains(value): quality = value
            case "frames": frames = value == "60" ? 60 : 30
            case "sound":
                macSound = value == "Mac" || value == "both"
                microphone = value == "microphone" || value == "both"
            case "format": hevc = value == "HEVC"
            case "bitrate": megabits = min(max(number ?? 0, 0), 200)
            case "folder" where !value.isEmpty: folder = value
            case "pointer": pointer = value != "false"
            case "countdown": countdown = seconds(number)
            case "remember": remember = value
            case "announce" where ["outside", "unseen"].contains(value): announce = value
            case "without": without = pid_t(value)
            case "shot": shot = value == "yes"
            case "delay": delay = seconds(number)
            case "copy": copy = value != "no"
            case "save": save = value != "no"
            case "thumb": thumb = value
            case "keep": keep = value
            default: break
            }
        }
        if shot { (countdown, macSound, microphone) = (delay, false, false) }
        if !save { copy = true }
        // Only one stays there, and among screenshots the person saved none is ever deleted.
        if let keep, URL(fileURLWithPath: keep).resolvingSymlinksInPath() == directory.resolvingSymlinksInPath() { self.keep = nil }
        // Whoever asked from outside cannot make it start unnoticed. A region or window for a screenshot is chosen by hand.
        if announce == "outside", !shot || what == .screen { countdown = max(countdown, 3) }
    }

    /// The program of the menu that may still be on the screen. After a delay it is long gone, and a menu of that program that is
    /// open then was opened to be in the screenshot.
    var closing: pid_t? { shot && countdown > 0 ? nil : without }

    /// The size of the film for a picture of this many dots: never larger, shape kept, sides even.
    /// H.264 takes at most 4096 a side, so a larger picture is made to fit.
    func size(of source: CGSize) -> (width: Int, height: Int) {
        var share = 1.0
        if let lines { share = min(share, Double(lines) / min(source.width, source.height)) }
        share = min(share, (hevc ? 8192 : 4096) / max(source.width, source.height))
        func even(_ side: CGFloat) -> Int { max(2, Int(side * share / 2 + 0.001) * 2) }
        return (even(source.width), even(source.height))
    }

    /// Bits each second. A screen stands still much of the time, and then far less is used than this allows.
    func bits(_ width: Int, _ height: Int) -> Int {
        if megabits > 0 { return Int(megabits * 1_000_000) }
        let each = ["small": 0.03, "good": 0.07, "best": 0.15][quality] ?? 0.07
        // Twice the frames do not need twice the room: each differs less from the one before.
        let rate = frames == 60 ? 45.0 : 30
        return max(500_000, Int(Double(width * height) * rate * each * (hevc ? 0.65 : 1)))
    }

    private var directory: URL { URL(fileURLWithPath: (folder as NSString).expandingTildeInPath, isDirectory: true) }
    /// "Recording 2026-12-25 at 02.40.11.mov" or "Screenshot ….png" in the folder. Never one that is already there.
    func newFile(at date: Date = Date(), in directory: URL? = nil) throws -> URL {
        let directory = directory ?? self.directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isFolder), isFolder.boolValue,
            FileManager.default.isWritableFile(atPath: directory.path)
        else { throw Problem("The \(shot ? "screenshot" : "film") cannot be saved in \(folder).") }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "\(shot ? "Screenshot" : "Recording") \(stamp.string(from: date))"
        for number in 1...99 {
            let file = directory.appendingPathComponent("\(name)\(number == 1 ? "" : " \(number)").\(shot ? "png" : "mov")")
            if !FileManager.default.fileExists(atPath: file.path) { return file }
        }
        throw Problem("There are too many \(shot ? "screenshots" : "films") of this moment already.")
    }
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ what: String) { errorDescription = what }
}
