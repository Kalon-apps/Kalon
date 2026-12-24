@preconcurrency import AVFoundation

/// The file being made. Pictures go to the hardware encoder as they come from macOS, and every second what there is
/// so far is closed off, so the film plays also when this program or the Mac never gets to finish it.
/// Everything is called on one queue.
final class Film {
    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let one: CMTime
    private var macSound: AVAssetWriterInput?, voice: AVAssetWriterInput?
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
        if plan.macSound { macSound = sound() }
        if plan.microphone { voice = sound() }
        guard writer.startWriting() else { throw writer.error ?? Problem("The film could not be begun.") }
    }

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
        guard writer.status == .writing, let last, now - last.presentationTimeStamp >= CMTime(value: 9, timescale: 10),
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
        guard writer.status == .writing, last != nil, sample.presentationTimeStamp >= first, let input = isVoice ? voice : macSound,
            input.isReadyForMoreMediaData
        else { return false }
        return input.append(sample)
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
