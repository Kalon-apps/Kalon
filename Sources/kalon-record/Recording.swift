@preconcurrency import AVFoundation
import AppKit
@preconcurrency import ScreenCaptureKit

/// Takes pictures and sound from macOS into a film until told to stop.
final class Recording: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {  // all of it is touched on its queue
    private let queue = DispatchQueue(label: "kalon-record")
    private var stream: SCStream?, ending = false
    private var awake: NSObjectProtocol?
    var film: Film?
    /// Once, when the film is closed: where it is, or nil when there is none, and what went wrong.
    var ended: (URL?, String?) -> Void = { _, _ in }
    /// Once, when the first picture is in.
    var began: (URL) -> Void = { _ in }
    private var watch: DispatchSourceTimer?

    /// A little more often than wanted. Asked for exactly, a picture that comes a hair early is dropped, the next one is a
    /// screen refresh late, and the film stutters.
    static func interval(_ frames: Int) -> CMTime { CMTime(value: 10, timescale: CMTimeScale(frames * 11)) }

    func start(_ target: Target, _ plan: Plan) async throws {
        let sight = try await Sight(target, plan)
        let size = plan.size(of: sight.size)

        let setup = SCStreamConfiguration()
        (setup.width, setup.height) = size  // macOS scales before the pictures get here
        if let part = sight.part { setup.sourceRect = part }
        setup.minimumFrameInterval = Self.interval(plan.frames)
        setup.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange  // what the encoder takes as it is
        setup.colorSpaceName = CGColorSpace.sRGB
        setup.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        setup.queueDepth = 6
        setup.showsCursor = plan.pointer
        setup.ignoreShadowsSingleWindow = true  // a film has no see-through, so a shadow would be a black rim
        setup.capturesAudio = plan.macSound
        setup.excludesCurrentProcessAudio = true
        setup.sampleRate = 48_000
        setup.channelCount = 2
        setup.captureMicrophone = plan.microphone

        // Begun on the queue, so that a stop either comes before and nothing is made, or finds it and closes it.
        let film: Film? = try queue.sync {
            guard !ending else { return nil }
            self.film = try Film(plan.newFile(), width: size.width, height: size.height, plan: plan)
            return self.film
        }
        guard let film else { return }
        let stream = SCStream(filter: sight.filter, configuration: setup, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            if plan.macSound { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
            if plan.microphone { try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue) }
            queue.sync { self.stream = stream }
            try await stream.startCapture()
        } catch {
            queue.sync { film.finish(at: .zero) { _ in } }
            throw error
        }
        queue.async {
            guard !self.ending else { return }
            // A long meeting is watched without a touch: neither the screen nor the Mac may doze off meanwhile.
            self.awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Recording the screen")
            self.look(after: sight.window)
            guard let later = sight.later else { return }
            self.queue.asyncAfter(deadline: .now() + 1) { if !self.ending { stream.updateContentFilter(later) { _ in } } }
        }
    }

    /// Once a second: a window that was closed, a disk that fills up, a writer that gave up.
    private func look(after window: CGWindowID?) {
        guard !ending, let film else { return }
        var seconds = 0
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            seconds += 1
            film.still(at: CMClockGetTime(CMClockGetHostTimeClock()))
            if film.problem != nil { end(because: film.problem?.localizedDescription) }
            if film.frames == 0, seconds >= 10 { end(because: "macOS sent no picture.") }
            if let window, (CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [Any])?.isEmpty ?? true {
                end(because: "The window was closed.")
            }
            if Self.room(beside: film.url) < 300_000_000 { end(because: "The disk is nearly full.") }
        }
        timer.resume()
        watch = timer
    }
    static func room(beside file: URL) -> Int64 {
        let values = try? file.deletingLastPathComponent().resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        ])
        return room(important: values?.volumeAvailableCapacityForImportantUsage, plain: values?.volumeAvailableCapacity)
    }
    /// Whichever says more: macOS answers 0 for important things on other drives, and on its own counts what it can clear away.
    static func room(important: Int64?, plain: Int?) -> Int64 {
        [important, plain.map(Int64.init)].compactMap { $0 }.max() ?? .max
    }

    func stream(_: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !ending, let film, sample.isValid else { return }
        switch type {
        case .screen:
            // Only a whole new picture. While nothing changes macOS says so without one.
            guard let notes = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                notes.first?[.status] as? Int == SCFrameStatus.complete.rawValue
            else { return }
            let first = film.frames == 0
            film.picture(sample)
            if first, film.frames == 1 { began(film.url) }
        case .audio: film.sound(sample, voice: false)
        case .microphone: film.sound(sample, voice: true)
        @unknown default: break
        }
    }
    func stream(_: SCStream, didStopWithError error: Error) {
        // "Stop sharing" in the menu bar of macOS is a stop like any other.
        let asked = (error as? SCStreamError)?.code == .userStopped
        queue.async { self.end(because: asked ? nil : error.localizedDescription) }
    }

    func stop(because reason: String? = nil) { queue.async { self.end(because: reason) } }
    private func end(because reason: String?) {
        guard !ending else { return }
        ending = true
        watch?.cancel()
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        guard let film else { return ended(nil, reason) }
        let close = { [self] in
            // Stopped before the first picture: there is no film, and nothing went wrong. A writer that failed says so.
            let failure = film.problem?.localizedDescription
            film.finish(at: now) { [self] kept in
                awake.map(ProcessInfo.processInfo.endActivity)
                ended(kept ? film.url : nil, reason ?? failure)
            }
        }
        guard let stream else { return close() }
        // macOS is asked to stop, but not waited for longer than this.
        var closed = false
        let once = { [queue] in
            queue.async {
                if !closed {
                    closed = true
                    close()
                }
            }
        }
        stream.stopCapture { _ in once() }
        queue.asyncAfter(deadline: .now() + 3) { once() }
    }
}
