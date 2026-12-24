@preconcurrency import AVFoundation
import AppKit
@preconcurrency import ScreenCaptureKit

/// What to take pictures of.
enum Target {
    case display(CGDirectDisplayID)
    /// Part of a display, in its points, counted from its top left.
    case region(CGDirectDisplayID, CGRect)
    case window(CGWindowID)
}

/// Takes pictures and sound from macOS into a film until told to stop.
final class Recording: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {  // all of it is touched on its queue
    private let queue = DispatchQueue(label: "kalon-record")
    private var stream: SCStream?, film: Film?, ending = false
    /// Once, when the film is closed: where it is, or nil when there is none, and what went wrong.
    var ended: (URL?, String?) -> Void = { _, _ in }
    /// Once, when the first picture is in.
    var began: (URL) -> Void = { _ in }
    private var watch: DispatchSourceTimer?

    func start(_ target: Target, _ plan: Plan) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let filter: SCContentFilter
        var part: CGRect?
        var window: CGWindowID?
        switch target {
        case .display(let id), .region(let id, _):
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw Problem("The display is gone.") }
            filter = SCContentFilter(display: display, excludingWindows: [])
            if case .region(_, let box) = target { part = box.intersection(CGRect(origin: .zero, size: filter.contentRect.size)) }
        case .window(let id):
            guard let one = content.windows.first(where: { $0.windowID == id }) else { throw Problem("The window is gone.") }
            filter = SCContentFilter(desktopIndependentWindow: one)
            window = id
        }
        let points = part?.size ?? filter.contentRect.size
        guard points.width >= 2, points.height >= 2 else { throw Problem("There is nothing to record there.") }
        let scale = CGFloat(filter.pointPixelScale)
        let size = plan.size(of: CGSize(width: points.width * scale, height: points.height * scale))

        let setup = SCStreamConfiguration()
        (setup.width, setup.height) = size  // macOS scales before the pictures get here
        if let part { setup.sourceRect = part }
        setup.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(plan.frames))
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

        let film = try Film(plan.newFile(), width: size.width, height: size.height, plan: plan)
        let stream = SCStream(filter: filter, configuration: setup, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            if plan.macSound { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
            if plan.microphone { try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue) }
            queue.sync { (self.film, self.stream) = (film, stream) }
            try await stream.startCapture()
        } catch {
            film.finish(at: .zero) { _ in }
            throw error
        }
        queue.async { self.look(after: window) }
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
    func stream(_: SCStream, didStopWithError error: Error) { queue.async { self.end(because: error.localizedDescription) } }

    func stop(because reason: String? = nil) { queue.async { self.end(because: reason) } }
    private func end(because reason: String?) {
        guard !ending else { return }
        ending = true
        watch?.cancel()
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        guard let film else { return ended(nil, reason) }
        let close = { [self] in
            film.finish(at: now) { [self] kept in ended(kept ? film.url : nil, reason ?? (kept ? nil : "Nothing was recorded.")) }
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
