import AVFoundation
import AppKit
import Testing

@testable import kalon_record

/// The helper's own parts, with made-up pictures. Nothing here looks at the screen, listens, or plays.
@Suite struct RecordingPlan {
    @Test func theWordsAreRead() {
        let plan = Plan(["region", "resolution=1080p", "quality=best", "frames=60", "sound=both", "format=HEVC", "bitrate=12", "pointer=false", "countdown=3"])
        #expect(plan.what == .region && plan.lines == 1080 && plan.quality == "best" && plan.frames == 60)
        #expect(plan.macSound && plan.microphone && plan.hevc && plan.megabits == 12 && !plan.pointer && plan.countdown == 3)
        let usual = Plan(["screen"])
        #expect(usual.macSound && !usual.microphone && !usual.hevc && usual.frames == 30 && usual.lines == nil && usual.pointer && usual.countdown == 0)
        #expect(Plan(["sound=none"]).macSound == false && Plan(["sound=microphone"]).macSound == false && Plan(["sound=microphone"]).microphone)
        #expect(Plan(["bitrate=nan", "countdown=inf", "quality=huge"]).megabits == 0 && Plan(["countdown=inf"]).countdown == 0)
    }
    @Test func aStartFromOutsideAlwaysCountsDown() {
        #expect(Plan(["announce=outside"]).countdown == 3)
        #expect(Plan(["countdown=0", "announce=outside", "countdown=1"]).countdown == 3)
        #expect(Plan(["announce=outside", "countdown=5"]).countdown == 5)
        #expect(Plan(["announce=unseen"]).countdown == 0 && Plan(["announce=unseen"]).announce == "unseen" && Plan([]).announce == nil)
        #expect(Plan(["without=4321"]).without == 4321 && Plan(["without=x"]).without == nil)
    }
    /// Asked for exactly as often as wanted, a picture that comes a hair early is dropped and the next is a screen refresh late.
    @Test(arguments: [30, 60]) func picturesMayComeAHairEarly(_ frames: Int) {
        let gap = Recording.interval(frames).seconds
        #expect(gap < 1 / Double(frames) - 0.001 && gap > 1 / (Double(frames) * 1.2))
    }
    @Test func neverLargerAndTheShapeStays() {
        let screen = CGSize(width: 3024, height: 1964)
        #expect(Plan([]).size(of: screen) == (3024, 1964))
        #expect(Plan(["resolution=1080p"]).size(of: screen) == (1662, 1080))
        #expect(Plan(["resolution=720p"]).size(of: CGSize(width: 1080, height: 1920)) == (720, 1280))
        #expect(Plan(["resolution=1440p"]).size(of: CGSize(width: 801, height: 601)) == (800, 600))
        #expect(Plan([]).size(of: CGSize(width: 6016, height: 3384)) == (4096, 2304))  // the most H.264 takes
        #expect(Plan(["format=HEVC"]).size(of: CGSize(width: 6016, height: 3384)) == (6016, 3384))
    }
    @Test func theRoomFollowsWhatIsAsked() {
        func bits(_ words: String...) -> Int { Plan(words).bits(1920, 1080) }
        #expect(bits("quality=small") < bits("quality=good") && bits("quality=good") < bits("quality=best"))
        #expect(bits("format=HEVC") < bits() && bits("frames=60") > bits() && bits("frames=60") < 2 * bits())
        #expect(bits("bitrate=7.5") == 7_500_000 && bits("bitrate=7.5", "quality=small") == 7_500_000)
        #expect(Plan([]).bits(16, 16) == 500_000)
    }
    /// On any drive but the Mac's own, macOS answers 0 to how much room there is for important things.
    @Test func anExternalDriveIsNotFull() {
        #expect(Recording.room(important: 0, plain: 400_000_000_000) == 400_000_000_000)
        #expect(Recording.room(important: 500, plain: 100) == 500, "what macOS would clear away counts")
        #expect(Recording.room(important: nil, plain: nil) == .max, "unknown is not full")
    }
    @Test func aFilmNeverWritesOverAnother() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-film-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let plan = Plan(["folder=\(folder.path)"]), now = Date()
        let first = try plan.newFile(at: now)
        #expect(first.lastPathComponent.hasPrefix("Recording 2") && first.pathExtension == "mov")
        try Data().write(to: first)
        #expect(try plan.newFile(at: now).lastPathComponent == first.deletingPathExtension().lastPathComponent + " 2.mov")
        try Data().write(to: folder.appendingPathComponent("plain"))
        #expect(throws: Problem.self) { try Plan(["folder=\(folder.path)/plain"]).newFile() }
    }
}

/// Films made of pictures drawn here, written as the real ones are.
@Suite(.serialized) struct WritingAFilm {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-film-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    private func time(_ seconds: Double) -> CMTime { CMTime(seconds: 100 + seconds, preferredTimescale: 600) }
    private func picture(_ seconds: Double, _ number: Int, width: Int = 320, height: Int = 240) -> CMSampleBuffer {
        var dots: CVPixelBuffer?
        CVPixelBufferCreate(
            nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &dots)
        CVPixelBufferLockBaseAddress(dots!, [])
        for plane in 0..<2 {
            memset(
                CVPixelBufferGetBaseAddressOfPlane(dots!, plane), Int32(plane == 0 ? 40 + number * 7 % 180 : 128),
                CVPixelBufferGetBytesPerRowOfPlane(dots!, plane) * CVPixelBufferGetHeightOfPlane(dots!, plane))
        }
        CVPixelBufferUnlockBaseAddress(dots!, [])
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: dots!, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time(seconds), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: dots!, formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &sample)
        return sample!
    }
    /// A tenth of a second of sound as macOS hands it over: silence, or a tone.
    private func silence(_ seconds: Double, rate: Double = 48_000, channels: AVAudioChannelCount = 2, tone: Double = 0) -> CMSampleBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
        let count = AVAudioFrameCount(rate / 10)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buffer.frameLength = count
        if tone > 0 {
            for channel in 0..<Int(channels) {
                for frame in 0..<Int(count) { buffer.floatChannelData![channel][frame] = Float(0.2 * sin(2 * .pi * tone * (seconds + Double(frame) / rate))) }
            }
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(rate)), presentationTimeStamp: time(seconds), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(
            allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription,
            sampleCount: CMItemCount(count), sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample)
        CMSampleBufferSetDataBufferFromAudioBufferList(
            sample!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: buffer.audioBufferList)
        return sample!
    }
    /// Ten pictures a second, with sound, a little slower than the encoder likes to be fed.
    private func feed(_ film: Film, seconds: Double, sound: Bool, voice: Bool = false) async throws {
        for number in 0..<Int(seconds * 10) {
            film.picture(picture(Double(number) / 10, number))
            if sound { film.sound(silence(Double(number) / 10), voice: false) }
            if voice { film.sound(silence(Double(number) / 10), voice: true) }
            try await Task.sleep(for: .milliseconds(12))
        }
    }
    /// How loud one tone is in the middle of the first track of sound, which is all that many players play.
    private func loudness(of tone: Double, in file: URL) async throws -> Double {
        let film = AVURLAsset(url: file)
        let track = try #require(try await film.loadTracks(withMediaType: .audio).first)
        let reader = try AVAssetReader(asset: film)
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
                AVNumberOfChannelsKey: 1, AVSampleRateKey: 48_000,
            ])
        reader.add(output)
        #expect(reader.startReading())
        var all: [Float] = []
        while let sample = output.copyNextSampleBuffer(), let data = CMSampleBufferGetDataBuffer(sample) {
            var part = [Float](repeating: 0, count: CMBlockBufferGetDataLength(data) / 4)
            CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: part.count * 4, destination: &part)
            all += part
        }
        let middle = all.dropFirst(all.count / 4).prefix(all.count / 2)
        var (x, y) = (0.0, 0.0)
        for (index, value) in middle.enumerated() {
            let turn = 2 * .pi * tone * Double(index) / 48_000
            (x, y) = (x + Double(value) * cos(turn), y + Double(value) * sin(turn))
        }
        return 2 * (x * x + y * y).squareRoot() / Double(max(1, middle.count))
    }
    @Test func theMacAndTheVoiceAreBothInTheOneTrack() async throws {
        let file = folder.appendingPathComponent("both.mov")
        let film = try Film(file, width: 320, height: 240, plan: Plan(["sound=both"]))
        for number in 0..<30 {
            let now = Double(number) / 10
            film.picture(picture(now, number))
            film.sound(silence(now, tone: 440), voice: false)
            film.sound(silence(now, rate: 44_100, channels: 1, tone: 1000), voice: true)
            try await Task.sleep(for: .milliseconds(12))
        }
        #expect(await close(film, at: 3))
        let before = try await facts(file)
        #expect(before.sounds == 2)
        #expect(try await loudness(of: 1000, in: file) < 0.02, "the voice is not in the first track yet")
        #expect(await Mixing.oneTrack(file))
        let after = try await facts(file)
        #expect(after.sounds == 1 && after.codec == before.codec && after.pictures == before.pictures && after.width == before.width)
        #expect(abs(after.seconds - before.seconds) < 0.1)
        #expect(try await loudness(of: 440, in: file) > 0.1)
        #expect(try await loudness(of: 1000, in: file) > 0.1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["both.mov"])
    }
    @Test func aFilmThatCannotBeMixedStaysAsItIs() async throws {
        let file = folder.appendingPathComponent("odd.mov")
        try Data("not a film".utf8).write(to: file)
        #expect(await !Mixing.oneTrack(file))
        #expect(try Data(contentsOf: file) == Data("not a film".utf8))
    }
    private func close(_ film: Film, at seconds: Double) async -> Bool {
        await withCheckedContinuation { waiting in film.finish(at: time(seconds)) { waiting.resume(returning: $0) } }
    }
    private func facts(_ file: URL) async throws -> (seconds: Double, width: Double, sounds: Int, codec: FourCharCode, pictures: Int) {
        let film = AVURLAsset(url: file)
        let video = try #require(try await film.loadTracks(withMediaType: .video).first)
        let size = try await video.load(.naturalSize)
        let codec = try await video.load(.formatDescriptions).first.map(CMFormatDescriptionGetMediaSubType) ?? 0
        let reader = try AVAssetReader(asset: film)
        let output = AVAssetReaderTrackOutput(track: video, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        #expect(reader.startReading())
        var pictures = 0
        while output.copyNextSampleBuffer() != nil { pictures += 1 }
        return (
            try await film.load(.duration).seconds, size.width, try await film.loadTracks(withMediaType: .audio).count, codec, pictures)
    }

    @Test func itPlaysAndAStillScreenLastsToTheEnd() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.mov")
        let film = try Film(file, width: 320, height: 240, plan: Plan(["sound=Mac"]))
        try await feed(film, seconds: 2, sound: true)
        #expect(await close(film, at: 5))  // nothing changed for three seconds
        let made = try await facts(file)
        #expect(made.seconds > 4.8 && made.seconds < 5.3 && made.width == 320 && made.sounds == 1 && made.codec == kCMVideoCodecType_H264)
        #expect(made.pictures >= 20 && film.dropped == 0)
    }
    @Test func soundAndFormatAreAsAsked() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        for (words, sounds, codec) in [("sound=none", 0, kCMVideoCodecType_H264), ("sound=both", 2, kCMVideoCodecType_H264), ("format=HEVC", 1, kCMVideoCodecType_HEVC)] {
            let file = folder.appendingPathComponent("\(sounds)\(codec).mov")
            let plan = Plan([words])
            let film = try Film(file, width: 320, height: 240, plan: plan)
            try await feed(film, seconds: 1, sound: plan.macSound, voice: plan.microphone)
            #expect(await close(film, at: 1))
            let made = try await facts(file)
            #expect(made.sounds == sounds && made.codec == codec, "\(words)")
        }
    }
    /// A crash, a full disk or a power cut leaves the file as it is at that moment. This takes it at such a moment.
    @Test func whatIsWrittenPlaysBeforeItIsClosed() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.mov"), cut = folder.appendingPathComponent("cut.mov")
        let film = try Film(file, width: 320, height: 240, plan: Plan(["sound=Mac"]))
        try await feed(film, seconds: 6, sound: true)
        try await Task.sleep(for: .milliseconds(500))
        try FileManager.default.copyItem(at: file, to: cut)
        let made = try await facts(cut)
        #expect(made.seconds > 3 && made.pictures > 30 && made.sounds == 1, "\(made)")
        _ = await close(film, at: 6)
    }
    /// A screen on which nothing moves sends no pictures, while the sound goes on. None of it may get lost.
    @Test func soundGoesOnWhileTheScreenStandsStill() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.mov"), cut = folder.appendingPathComponent("cut.mov")
        let film = try Film(file, width: 320, height: 240, plan: Plan(["sound=Mac"]))
        film.picture(picture(0, 0))
        for number in 0..<80 {
            film.sound(silence(Double(number) / 10), voice: false)
            if number % 10 == 9 { film.still(at: time(Double(number) / 10)) }  // once a second, as the recording does
            try await Task.sleep(for: .milliseconds(12))
        }
        try await Task.sleep(for: .milliseconds(500))
        try FileManager.default.copyItem(at: file, to: cut)
        let early = try await facts(cut)
        #expect(early.seconds > 4 && early.sounds == 1, "cut off: \(early)")
        #expect(await close(film, at: 8))
        let sound = try #require(try await AVURLAsset(url: file).loadTracks(withMediaType: .audio).first)
        #expect(try await sound.load(.timeRange).duration.seconds > 7.5)
    }
    /// A sound that stops coming, or never comes, must not keep the rest of a cut-off film from the disk. One that comes
    /// late, as a microphone may, goes on where the silence ends.
    @Test(arguments: ["voice stops", "voice never", "no sound at all", "voice late"])
    func aCutFilmReachesItsEndWithASoundMissing(_ how: String) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.mov"), cut = folder.appendingPathComponent("cut.mov")
        let film = try Film(file, width: 320, height: 240, plan: Plan(["sound=both"]))
        for number in 0..<100 {
            let at = Double(number) / 10
            film.picture(picture(at, number))
            if how != "no sound at all" { film.sound(silence(at), voice: false) }
            if how == "voice stops" && number < 50 { film.sound(silence(at), voice: true) }
            if how == "voice late" && number >= 60 { film.sound(silence(at, rate: 24_000, channels: 1), voice: true) }
            if number % 10 == 9 { film.still(at: time(at)) }
            try await Task.sleep(for: .milliseconds(12))
        }
        try await Task.sleep(for: .milliseconds(500))
        try FileManager.default.copyItem(at: file, to: cut)
        let early = try await facts(cut)
        #expect(early.seconds > 7.5 && early.sounds == 2, "cut off: \(early)")
        #expect(film.problem == nil)
        #expect(await close(film, at: 10))
        let made = try await facts(file)
        #expect(made.seconds > 9.8 && made.seconds < 10.3 && made.sounds == 2, "\(made)")
    }
    /// A picture taken just before the last one was shown again arrives after it. The film must go on.
    @Test func aPictureThatComesLateDoesNoHarm() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.mov")
        let film = try Film(file, width: 320, height: 240, plan: Plan(["sound=Mac"]))
        film.picture(picture(0, 0))
        try await Task.sleep(for: .milliseconds(100))
        film.still(at: time(2))
        #expect(film.sound(silence(1.9), voice: false), "sound from just before the last picture is kept")
        film.picture(picture(1.99, 1))
        try await Task.sleep(for: .milliseconds(100))
        film.picture(picture(2.5, 2))
        try await Task.sleep(for: .milliseconds(100))
        #expect(film.problem == nil && film.frames == 3)
        #expect(await close(film, at: 3))
        #expect(try await facts(file).pictures == 5)  // the four, and the last once more at the end
    }
    @Test func aStopBeforeTheFirstPictureIsNoFault() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let recording = Recording()
        recording.film = try Film(folder.appendingPathComponent("a.mov"), width: 320, height: 240, plan: Plan([]))
        let ended: (URL?, String?) = await withCheckedContinuation { waiting in
            recording.ended = { waiting.resume(returning: ($0, $1)) }
            recording.stop()
        }
        #expect(ended.0 == nil && ended.1 == nil, "\(ended)")
    }
    /// The small picture comes from what is still at hand when the film is closed, and leaves the film alone.
    @Test func aClosedFilmStillHasItsLastPicture() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.mov"), thumb = folder.appendingPathComponent("last-film.png")
        let film = try Film(file, width: 1120, height: 700, plan: Plan(["sound=none"]))
        #expect(film.lastPicture == nil)
        for number in 0..<5 {
            film.picture(picture(Double(number) / 10, number, width: 1120, height: 700))
            try await Task.sleep(for: .milliseconds(12))
        }
        #expect(await close(film, at: 1))
        let before = try Data(contentsOf: file)
        Still.thumb(of: film.lastPicture, to: thumb.path)
        let small = try #require(NSBitmapImageRep(data: Data(contentsOf: thumb)))
        #expect(small.pixelsWide == 560 && small.pixelsHigh == 350)
        // The last picture is a gray of 40 + 4 * 7, in the range that films use.
        let gray = try #require(small.colorAt(x: 280, y: 175)?.usingColorSpace(.sRGB))
        #expect(gray.redComponent > 0.1 && gray.redComponent < 0.35 && abs(gray.redComponent - gray.blueComponent) < 0.03, "\(gray)")
        #expect(try Data(contentsOf: file) == before)
    }
    @Test func withoutAPictureNoFileStays() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.mov")
        let film = try Film(file, width: 320, height: 240, plan: Plan([]))
        film.sound(silence(0), voice: false)
        #expect(await close(film, at: 1) == false && !FileManager.default.fileExists(atPath: file.path))
    }
}

/// The frame and the pointing, as if the mouse and keys did it. Nothing is shown.
@MainActor @Suite struct ChoosingAPlace {
    private func key(_ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
    }
    @Test func returnStartsAndEscLeaves() {
        let view = PickView(.region, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        var got: [CGRect] = []
        var left = 0
        view.picked = { box, window in if let box, window == nil { got.append(box) } }
        view.left = { left += 1 }
        view.keyDown(with: key(36))
        #expect(got.isEmpty, "no frame yet")
        view.drag(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 100, y: 900))
        #expect(view.box == CGRect(x: 100, y: 200, width: 200, height: 400), "cut to the screen")
        view.keyDown(with: key(36))
        view.keyDown(with: key(53))
        #expect(got == [CGRect(x: 100, y: 200, width: 200, height: 400)] && left == 1)
    }
    /// A display can be smaller than when the frame was drawn on it, and nothing may be left of the frame.
    @Test func aFrameThatNoLongerFitsIsDropped() {
        let view = PickView(.region, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        for gone in [CGRect(x: 900, y: 100, width: 300, height: 200), CGRect(x: 100, y: 700, width: 300, height: 200), CGRect(x: 790, y: 100, width: 300, height: 200)] {
            view.restore(gone)
            #expect(view.box == nil, "\(gone)")
        }
        view.restore(CGRect(x: 700, y: 100, width: 300, height: 200))  // counted from the top
        #expect(view.box == CGRect(x: 700, y: 300, width: 100, height: 200))
    }
    @Test func returnTakesNoFrameTooSmallToSee() {
        let view = PickView(.region, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        var got = 0
        view.picked = { _, _ in got += 1 }
        view.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 105, y: 300))  // the button is still down
        view.keyDown(with: key(36))
        #expect(got == 0)
    }
    /// The words that cancel a recording are clicked while another program is in front, so the first click must count.
    @Test func theFirstClickOnTheWordsCounts() throws {
        var clicked = 0
        let words = Notice.pill("Click here to cancel.") { clicked += 1 }
        let inside = try #require(words.hitTest(NSPoint(x: 6, y: 19)))  // beside the letters too
        #expect(inside.acceptsFirstMouse(for: nil))
        let press = NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        inside.mouseDown(with: press)
        #expect(clicked == 1)
    }
    @Test func pointingTakesTheWindowUnderThePointer() {
        let view = PickView(.window, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        view.under = { $0.x < 400 ? (7, CGRect(x: 10, y: 10, width: 300, height: 200)) : nil }
        view.point(at: CGPoint(x: 50, y: 50))
        #expect(view.box == CGRect(x: 10, y: 10, width: 300, height: 200))
        view.point(at: CGPoint(x: 500, y: 50))
        #expect(view.box == nil)
    }
    @Test func theLastFrameIsRemembered() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-region-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(LastRegion.read(path) == nil)
        LastRegion.keep(3, CGRect(x: 10, y: 20, width: 300, height: 200), at: path)
        let back = try #require(LastRegion.read(path))
        #expect(back.0 == 3 && back.1 == CGRect(x: 10, y: 20, width: 300, height: 200))
        for bad in ["", "1 2 3", "nan 0 0 100 100", "1 0 0 3 3", "-1 0 0 100 100"] {
            try bad.write(toFile: path, atomically: true, encoding: .utf8)
            #expect(LastRegion.read(path) == nil, "\(bad)")
        }
        // Counted from the bottom on a screen, from the top on a display, and back again.
        let box = CGRect(x: 1, y: 2, width: 30, height: 40)
        #expect(flipped(box, in: 100) == CGRect(x: 1, y: 58, width: 30, height: 40) && flipped(flipped(box, in: 100), in: 100) == box)
    }
    /// `KALON_PICTURES=FOLDER` saves what the layer looks like, drawn over a light and a dark made-up desktop.
    @Test func theLayerCanBeDrawn() throws {
        guard let out = ProcessInfo.processInfo.environment["KALON_PICTURES"] else { return }
        for (name, ground, mode, box) in [
            ("region-light", 0.92, PickView.Mode.region, CGRect(x: 180, y: 120, width: 520, height: 300)),
            ("region-dark", 0.12, .region, CGRect(x: 180, y: 120, width: 520, height: 300)), ("region-empty", 0.5, .region, .null),
            ("region-low", 0.92, .region, CGRect(x: 600, y: 4, width: 290, height: 120)),
            ("window-light", 0.92, .window, CGRect(x: 120, y: 80, width: 600, height: 380)),
            ("window-dark", 0.12, .window, CGRect(x: 120, y: 80, width: 600, height: 380)),
        ] {
            let size = NSSize(width: 900, height: 560)
            let view = PickView(mode, frame: CGRect(origin: .zero, size: size))
            view.box = box.isNull ? nil : box
            let map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
            NSColor(white: ground, alpha: 1).setFill()
            view.bounds.fill()
            view.draw(view.bounds)
            NSGraphicsContext.restoreGraphicsState()
            try map.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
    }
}

/// With two screens, Return has to reach the one that shows the last region, wherever the pointer is.
@MainActor @Suite struct LastRegionOnAnotherScreen {
    @Test func theKeyboardGoesToTheScreenWithTheFrame() {
        let views = (0..<3).map { _ in PickView(.region, frame: CGRect(x: 0, y: 0, width: 800, height: 600)) }
        #expect(Picker.keyed(views, under: 1) == 1)
        views[2].restore(CGRect(x: 10, y: 10, width: 200, height: 100))
        #expect(Picker.keyed(views, under: 0) == 2)
        #expect(Picker.keyed(views, under: nil) == 2)
        #expect(Picker.keyed([], under: nil) == nil)
    }
}
