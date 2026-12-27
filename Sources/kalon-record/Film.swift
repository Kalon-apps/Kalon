@preconcurrency import AVFoundation

/// The file being made. Pictures go to the hardware encoder as they come from macOS, and every second what there is
/// so far is closed off, so the film plays also when this program or the Mac never gets to finish it.
/// Everything is called on one queue.
final class Film {
    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let one: CMTime
    /// One track of sound, how far it has got, and how far silence had to be put in for it.
    private final class Sound {
        let input: AVAssetWriterInput
        var end = CMTime.invalid, filled = CMTime.invalid
        /// Every track keeps to the form of what was first put in it: the writer gives up at a change.
        var format: AVAudioFormat?
        var converter: AVAudioConverter?
        init(_ input: AVAssetWriterInput) { self.input = input }
    }
    private var macSound: Sound?, voice: Sound?
    private var last: CMSampleBuffer?, first = CMTime.invalid
    private(set) var frames = 0, dropped = 0

    init(_ url: URL, width: Int, height: Int, plan: Plan) throws {
        self.url = url
        one = CMTime(value: 1, timescale: CMTimeScale(plan.frames))
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.movieFragmentInterval = CMTime(seconds: 1, preferredTimescale: 600)
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: plan.bits(width, height), AVVideoExpectedSourceFrameRateKey: plan.frames,
            AVVideoMaxKeyFrameIntervalDurationKey: 4, AVVideoAllowFrameReorderingKey: false,
        ]
        if !plan.hevc { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        video = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: plan.hevc ? AVVideoCodecType.hevc : .h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
                AVVideoCompressionPropertiesKey: compression,
            ])
        video.expectsMediaDataInRealTime = true
        writer.add(video)
        func sound() -> AVAssetWriterInput {
            let input = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000])
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            return input
        }
        if plan.macSound { macSound = Sound(sound()) }
        if plan.microphone { voice = Sound(sound()) }
        guard writer.startWriting() else { throw writer.error ?? Problem("The film could not be begun.") }
    }

    /// What was filmed last. It is still at hand, so nothing has to be read back from the film.
    var lastPicture: Still? { last.flatMap(CMSampleBufferGetImageBuffer).flatMap(Still.init) }

    var problem: Error? { writer.status == .failed ? writer.error ?? Problem("The film could not be written.") : nil }

    func picture(_ sample: CMSampleBuffer) {
        guard writer.status == .writing else { return }
        var sample = sample
        if let last {
            // One taken just before the last picture was shown again comes too late for its own time. It follows at once.
            if sample.presentationTimeStamp <= last.presentationTimeStamp {
                guard let later = again(sample, at: last.presentationTimeStamp + CMTime(value: 1, timescale: 600)) else { return }
                sample = later
            }
        } else {
            first = sample.presentationTimeStamp
            writer.startSession(atSourceTime: first)
        }
        if video.isReadyForMoreMediaData, video.append(sample) { frames += 1 } else { dropped += 1 }
        last = sample
    }
    /// A screen that stands still sends no pictures, and without one the file is not closed off, so it would not play
    /// when it is cut off. The last picture is shown again, which costs next to nothing.
    func still(at now: CMTime) {
        guard writer.status == .writing else { return }
        if last != nil { [macSound, voice].compactMap { $0 }.forEach { fill($0, at: now) } }
        guard let last, now - last.presentationTimeStamp >= CMTime(value: 9, timescale: 10),
            video.isReadyForMoreMediaData, let again = again(last, at: now)
        else { return }
        video.append(again)
        self.last = again
    }
    private func again(_ sample: CMSampleBuffer, at time: CMTime) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(duration: one, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var copy: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: nil, sampleBuffer: sample, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy)
        return copy
    }
    /// What is heard before the first picture is left out.
    @discardableResult func sound(_ sample: CMSampleBuffer, voice isVoice: Bool) -> Bool {
        let time = sample.presentationTimeStamp
        guard writer.status == .writing, last != nil, time >= first, let sound = isVoice ? voice : macSound,
            !sound.filled.isValid || time >= sound.filled, sound.input.isReadyForMoreMediaData, let description = sample.formatDescription
        else { return false }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        var sample = sample
        if let kept = sound.format, kept != format {
            guard let other = Self.fit(sample, format, to: kept, with: &sound.converter) else { return false }
            sample = other
        }
        guard sound.input.append(sample) else { return false }
        sound.format = sound.format ?? format
        sound.end = time + sample.duration
        return true
    }
    /// A film that is cut off plays only as far as every track has reached the disk. So a sound that stops coming, or never
    /// comes (a microphone taken out), is made up for with silence, a second behind, where one that is only late still fits.
    private func fill(_ sound: Sound, at now: CMTime) {
        let second = CMTime(value: 1, timescale: 1)
        var from = sound.end.isValid ? sound.end : first
        guard now - from >= second + second else { return }
        while from < now - second, sound.input.isReadyForMoreMediaData {
            let length = min(now - second - from, CMTime(value: 1, timescale: 2))
            let format = sound.format ?? AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
            guard let quiet = Self.silence(format, at: from, for: length), sound.input.append(quiet) else { return }
            sound.format = format
            from = from + quiet.duration
            (sound.end, sound.filled) = (from, from)
        }
    }
    private static func silence(_ format: AVAudioFormat, at time: CMTime, for length: CMTime) -> CMSampleBuffer? {
        let count = AVAudioFrameCount(length.seconds * format.sampleRate)
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return nil }
        buffer.frameLength = count
        for part in UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList) { memset(part.mData, 0, Int(part.mDataByteSize)) }
        return packed(buffer, at: time)
    }
    /// Another microphone, another form: it is turned into the track's.
    private static func fit(
        _ sample: CMSampleBuffer, _ format: AVAudioFormat, to kept: AVAudioFormat, with converter: inout AVAudioConverter?
    ) -> CMSampleBuffer? {
        if converter?.inputFormat != format { converter = AVAudioConverter(from: format, to: kept) }
        let count = CMSampleBufferGetNumSamples(sample)
        let room = AVAudioFrameCount(Double(count) * kept.sampleRate / format.sampleRate) + 32
        guard let converter, let given = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
            let made = AVAudioPCMBuffer(pcmFormat: kept, frameCapacity: room)
        else { return nil }
        given.frameLength = AVAudioFrameCount(count)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count), into: given.mutableAudioBufferList) == noErr
        else { return nil }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = given
        var failure: NSError?
        converter.convert(to: made, error: &failure) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        return failure == nil && made.frameLength > 0 ? packed(made, at: sample.presentationTimeStamp) : nil
    }
    private static func packed(_ buffer: AVAudioPCMBuffer, at time: CMTime) -> CMSampleBuffer? {
        let format = buffer.format, count = buffer.frameLength
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(format.sampleRate)), presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(
            allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
            formatDescription: format.formatDescription, sampleCount: CMItemCount(count), sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample)
        guard let sample,
            CMSampleBufferSetDataBufferFromAudioBufferList(
                sample, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: buffer.audioBufferList) == noErr
        else { return nil }
        return sample
    }

    /// Closes the film. A screen that stood still sent no pictures, so the last one is shown again at the end.
    /// false: there is no film, and nothing is left behind.
    func finish(at end: CMTime, _ done: @escaping (Bool) -> Void) {
        guard let last, writer.status == .writing else {
            // A writer that failed has closed off what it had; that stays.
            let kept = writer.status == .failed && frames > 1
            if writer.status == .writing { writer.cancelWriting() }
            if !kept { try? FileManager.default.removeItem(at: url) }
            done(kept)
            return
        }
        if end - last.presentationTimeStamp > one + one, video.isReadyForMoreMediaData, let last = again(last, at: end - one) {
            video.append(last)
        }
        if end > last.presentationTimeStamp { writer.endSession(atSourceTime: end) }
        writer.inputs.forEach { $0.markAsFinished() }
        nonisolated(unsafe) let writer = writer
        writer.finishWriting { [url] in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            done(writer.status == .completed || size > 0)
        }
    }
}
