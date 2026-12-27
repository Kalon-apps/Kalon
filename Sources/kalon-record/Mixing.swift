@preconcurrency import AVFoundation

/// Puts the sound of the Mac and the voice into one track once a film is closed, because many players play only the first.
/// The pictures are taken over as they are. While recording there are two, so that a film that is cut off still plays.
enum Mixing {
    /// false: the film is as it was.
    static func oneTrack(_ file: URL) async -> Bool {
        let files = FileManager.default
        // A folder of macOS's own on the same drive, so nothing half done is ever seen beside the film.
        guard let folder = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true) else { return false }
        defer { try? files.removeItem(at: folder) }
        let new = folder.appendingPathComponent(file.lastPathComponent)
        do {
            try await write(AVURLAsset(url: file), to: new)
            _ = try files.replaceItemAt(file, withItemAt: new)
            return true
        } catch { return false }
    }

    private static func write(_ film: AVAsset, to new: URL) async throws {
        let sounds = try await film.loadTracks(withMediaType: .audio)
        guard sounds.count > 1, let picture = try await film.loadTracks(withMediaType: .video).first else { throw Problem("There is nothing to mix.") }
        let form = try await picture.load(.formatDescriptions).first
        let reader = try AVAssetReader(asset: film)
        let writer = try AVAssetWriter(outputURL: new, fileType: .mov)
        writer.shouldOptimizeForNetworkUse = true
        let pictures = AVAssetReaderTrackOutput(track: picture, outputSettings: nil)
        let mixed = AVAssetReaderAudioMixOutput(
            audioTracks: sounds, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000])
        let pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [
            (pictures, AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: form)),
            (
                mixed,
                AVAssetWriterInput(
                    mediaType: .audio,
                    outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000])
            ),
        ]
        for (output, input) in pairs {
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output), writer.canAdd(input) else { throw Problem("It cannot be mixed.") }
            reader.add(output)
            writer.add(input)
        }
        guard reader.startReading(), writer.startWriting() else { throw reader.error ?? writer.error ?? Problem("It could not be read.") }
        writer.startSession(atSourceTime: .zero)
        await withTaskGroup(of: Void.self) { group in
            for (index, (output, input)) in pairs.enumerated() {
                group.addTask { await pour(output, into: input, DispatchQueue(label: "kalon.mixing.\(index)")) }
            }
        }
        guard reader.status == .completed, writer.status == .writing else {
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
