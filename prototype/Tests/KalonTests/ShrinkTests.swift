import AVFoundation
import AppKit
import Testing

@testable import Kalon

/// `kalon shrink`, as its own program, with a clipboard of its own.
@MainActor @Suite(.serialized) struct ShrinkingAFile {
    private let home = Home(), board = NSPasteboard(name: .init("kalon.test.\(UUID().uuidString)"))

    init() throws { try FileManager.default.createDirectory(at: home.folder, withIntermediateDirectories: true) }

    private func shrink(_ words: String...) async throws -> (said: String, worked: Bool) {
        let program = Project.folder.appendingPathComponent(".build/debug/kalon-shrink")
        let board = board.name.rawValue
        return try await Task.detached {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = program
            process.arguments = words
            process.environment = ["KALON_CLIPBOARD": board, "HOME": NSHomeDirectory()]
            process.standardOutput = pipe
            try process.run()
            let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (said, process.terminationStatus == 0)
        }.value
    }
    /// Noise, because it is hard to make small.
    private func noise(_ width: Int, _ height: Int, clear: Bool = false) -> CGImage {
        var dots = (0..<width * height).flatMap { _ -> [UInt8] in
            let dot = UInt32.random(in: 0...0xFFFFFF)
            return [UInt8(dot & 255), UInt8(dot >> 8 & 255), UInt8(dot >> 16), 255]
        }
        if clear { for at in 0..<dots.count / 8 { dots[at] = 0 } }
        let page = CGContext(
            data: &dots, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return page.makeImage()!
    }
    private func picture(_ name: String, clear: Bool = false) throws -> URL {
        let file = home.folder.appendingPathComponent(name)
        try NSBitmapImageRep(cgImage: noise(900, 600, clear: clear)).representation(using: .png, properties: [:])!.write(to: file)
        return file
    }
    private func size(_ name: String) -> Int { (try? Data(contentsOf: home.folder.appendingPathComponent(name)))?.count ?? 0 }

    @Test func aPictureFitsAndTheFirstOneStays() async throws {
        let file = try picture("a b.png")
        let before = size("a b.png")
        let first = try await shrink("0.3 MB", file.path)
        #expect(first.worked && first.said.contains("ready to paste"), "\(first.said)")
        #expect((1...300_000).contains(size("a b small.jpg")) && size("a b.png") == before)
        #expect((board.readObjects(forClasses: [NSURL.self]) as? [URL])?.map(\.lastPathComponent) == ["a b small.jpg"])
        _ = try await shrink("0.3", file.path)
        #expect(size("a b small 2.jpg") > 0, "never writes over a file")
    }
    @Test func whatWasCopiedIsTaken() async throws {
        board.clearContents()
        board.writeObjects([try picture("copied.png") as NSURL])
        #expect(try await shrink("300 kb").worked && (1...300_000).contains(size("copied small.jpg")))
        board.clearContents()
        let nothing = try await shrink("")
        #expect(!nothing.worked && nothing.said.contains("Copy a picture"))
    }
    @Test func seeThroughPartsStay() async throws {
        let file = try picture("clear.png", clear: true)
        #expect(try await shrink("0.4", file.path).worked)
        let small = try #require(NSBitmapImageRep(data: Data(contentsOf: home.folder.appendingPathComponent("clear small.png"))))
        #expect(small.hasAlpha && small.colorAt(x: 2, y: 2)?.alphaComponent == 0 && size("clear small.png") <= 400_000)
    }
    @Test func whatIsSmallOrNoPictureIsLeftAlone() async throws {
        let small = try await shrink("50", try picture("x.png").path)
        #expect(!small.worked && small.said.contains("already"))
        home.write(String(repeating: "words ", count: 100_000), to: "notes.txt")
        let text = try await shrink("0.1", home.folder.appendingPathComponent("notes.txt").path)
        #expect(!text.worked && text.said.contains("not a picture or a video"), "\(text.said)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.folder.path).allSatisfy { !$0.contains("small") })
    }
    @Test func aVideoFitsAndKeepsItsLength() async throws {
        let file = home.folder.appendingPathComponent("film.mov")
        try await film(file)
        let before = size("film.mov")
        #expect(before > 2_000_000)
        let done = try await shrink("1", file.path)
        #expect(done.worked, "\(done.said)")
        #expect((100_000...1_000_000).contains(size("film small.mp4")) && size("film.mov") == before)
        let small = AVURLAsset(url: home.folder.appendingPathComponent("film small.mp4"))
        #expect(abs(try await small.load(.duration).seconds - 2) < 0.1)
        let tiny = try await shrink("0.004", file.path)
        #expect(!tiny.worked && tiny.said.contains("too long") && size("film small 2.mp4") == 0)
    }
    /// The launcher stops a command that takes too long, and nobody wants half a film beside theirs.
    @Test func stoppedHalfWayItLeavesNothing() async throws {
        let file = home.folder.appendingPathComponent("film.mov")
        try await film(file)
        let process = Process()
        process.executableURL = Project.folder.appendingPathComponent(".build/debug/kalon-shrink")
        process.arguments = ["1", file.path]
        process.environment = ["KALON_CLIPBOARD": board.name.rawValue, "HOME": NSHomeDirectory()]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        // Looked at all the while, because how fast it is depends on the Mac.
        var seen: Set<String> = []
        while process.isRunning {
            let names = try FileManager.default.contentsOfDirectory(atPath: home.folder.path).filter { $0 != "film.mov" }
            for name in names where size(name) < 100_000 || name.contains(".sb-") { seen.insert(name) }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(process.terminationStatus == 0 && size("film small.mp4") > 100_000)
        #expect(seen.isEmpty, "unfinished files beside it: \(seen)")
    }
    private func film(_ file: URL) async throws {
        let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000],
            ])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let pictures = (0..<4).map { _ in noise(640, 360) }
        for index in 0..<60 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32ARGB, nil, &buffer)
            CVPixelBufferLockBaseAddress(buffer!, [])
            CGContext(
                data: CVPixelBufferGetBaseAddress(buffer!), width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!),
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!.draw(
                    pictures[index % 4], in: CGRect(x: 0, y: 0, width: 640, height: 360))
            CVPixelBufferUnlockBaseAddress(buffer!, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            frames.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
    }
}
