@preconcurrency import AVFoundation

/// A video becomes an MP4 that plays everywhere. How long it is and how large it may be say how much each second may take,
/// and that says how many dots are worth keeping.
enum Video {
    static func shrink(_ file: URL, to limit: Int) async throws -> URL {
        let video = AVURLAsset(url: file)
        guard let picture = try? await video.loadTracks(withMediaType: .video).first else { throw Problem("It is not a picture or a video.") }
        let new = try newFile(for: file, "mp4")
        // Made somewhere else, so that stopping half way leaves nothing beside the film.
        let desk = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? FileManager.default.removeItem(at: desk) }
        let draft = desk.appendingPathComponent(new.lastPathComponent)
        let seconds = try await video.load(.duration).seconds
        let sound = try await video.loadTracks(withMediaType: .audio)
        var room = Double(limit) * 8 * 0.94 / max(seconds, 0.1)  // the rest is for the file around it
        for _ in 1...3 {
            let voice = sound.isEmpty ? 0 : min(96_000, room / 4)
            guard room - voice > 40_000 else { throw Problem("It is too long to be made that small.") }
            try await write(video, picture, sound, to: draft, bits: room - voice, voice: voice)
            let size = try FileManager.default.attributesOfItem(atPath: draft.path)[.size] as? Int ?? .max
            if size <= limit {
                try FileManager.default.moveItem(at: draft, to: new)
                return new
            }
            try FileManager.default.removeItem(at: draft)  // still too large
            room *= Double(limit) / Double(size) * 0.93
        }
        throw Problem("It cannot be made that small.")
    }

    /// The most dots these bits can fill well: about one bit for every 14 of them.
    private static func dots(_ size: CGSize, _ rate: Double, _ bits: Double) -> CGSize {
        let sides = [1, 2160, 1440, 1080, 720, 540, 360, 240].map { $0 == 1 ? 1 : $0 / min(size.width, size.height) }.filter { $0 <= 1 }
        let share = sides.first { size.width * size.height * $0 * $0 * rate * 0.07 <= bits } ?? sides.last ?? 1
        func even(_ side: CGFloat) -> CGFloat { max(2, (side * share / 2).rounded() * 2) }
        return CGSize(width: even(size.width), height: even(size.height))
    }

    private static func write(_ video: AVAsset, _ picture: AVAssetTrack, _ sound: [AVAssetTrack], to new: URL, bits: Double, voice: Double) async throws {
        let (natural, turn, rate) = try await picture.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let size = dots(CGSize(width: abs(natural.width), height: abs(natural.height)), Double(rate > 0 ? rate : 30), bits)
        let reader = try AVAssetReader(asset: video)
        let writer = try AVAssetWriter(outputURL: new, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        let frames = AVAssetReaderTrackOutput(
            track: picture, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        let film = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: bits, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                ],
            ])
        film.transform = turn
        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(frames, film)]
        if !sound.isEmpty {
            let plain: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 2, AVSampleRateKey: 44_100]
            let voices = AVAssetReaderAudioMixOutput(audioTracks: sound, audioSettings: plain)  // a screen recording has two
            // AAC knows only some rates.
            let kept = [96_000.0, 64_000, 48_000, 32_000].first { $0 <= voice } ?? 32_000
            pairs.append(
                (
                    voices,
                    AVAssetWriterInput(
                        mediaType: .audio,
                        outputSettings: [
                            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: kept < 64_000 ? 1 : 2, AVSampleRateKey: 44_100,
                            AVEncoderBitRateKey: kept,
                        ])
                ))
        }
        for (output, input) in pairs {
            output.alwaysCopiesSampleData = false
            input.expectsMediaDataInRealTime = false
            guard reader.canAdd(output), writer.canAdd(input) else { throw Problem("This kind of video cannot be made smaller.") }
            reader.add(output)
            writer.add(input)
        }
        guard reader.startReading(), writer.startWriting() else { throw reader.error ?? writer.error ?? Problem("It could not be read.") }
        writer.startSession(atSourceTime: .zero)
        await withTaskGroup(of: Void.self) { group in
            for (index, (output, input)) in pairs.enumerated() {
                group.addTask { await pour(output, into: input, DispatchQueue(label: "kalon.shrink.\(index)")) }
            }
        }
        guard reader.status == .completed else {
            writer.cancelWriting()
            throw reader.error ?? writer.error ?? Problem("It could not be read to the end.")
        }
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? Problem("It could not be written.") }
    }
    private static func pour(_ output: AVAssetReaderOutput, into input: AVAssetWriterInput, _ queue: DispatchQueue) async {
        nonisolated(unsafe) let output = output
        nonisolated(unsafe) let input = input  // each pair has a queue of its own
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            input.requestMediaDataWhenReady(on: queue) {
                while input.isReadyForMoreMediaData {
                    guard let next = output.copyNextSampleBuffer(), input.append(next) else {
                        input.markAsFinished()
                        done.resume()
                        return
                    }
                }
            }
        }
    }
}
