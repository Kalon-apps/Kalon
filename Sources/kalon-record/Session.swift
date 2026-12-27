@preconcurrency import AVFoundation
import AppKit

/// One run of the program, from the choosing to the finished film or screenshot.
final class Session {
    private let plan: Plan
    private let recording = Recording(), picker = Picker(), notice = Notice()
    private var stopped = false, closed = false, started = false
    private var signals: [DispatchSourceSignal] = []
    init(_ plan: Plan) { self.plan = plan }

    static func say(_ words: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data((words.replacingOccurrences(of: "\n", with: " ") + "\n").utf8))
    }
    private func leave(_ words: String, _ status: Int32 = 0) -> Never {
        Self.say(words)
        exit(status)
    }

    func listen() {
        for number in [SIGINT, SIGTERM] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in self?.stop() }
            source.resume()
            signals.append(source)
        }
        Thread.detachNewThread {
            while let line = readLine(), line != "stop" {}
            DispatchQueue.main.async { self.stop() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stop()
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        guard started else { leave("cancelled") }
        recording.stop()
        // Closing takes a moment. What is written stays playable also when it takes too long.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { if !self.closed { exit(1) } }
    }

    func begin() {
        // macOS asks here, at the first recording, and never before.
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            Self.say("fix screen_recording.access")
            leave("problem Allow Kalon in System Settings, Privacy & Security, Screen & System Audio Recording, then \(plan.shot ? "try" : "record") again.", 1)
        }
        if plan.shot, !plan.copy {
            // Nothing would be left of it, so that is said before anything is chosen.
            do { _ = try plan.newFile() } catch { leave("problem \(error.localizedDescription)", 1) }
        }
        guard plan.microphone else { return choose() }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: choose()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { allowed in
                DispatchQueue.main.async { allowed ? self.choose() : self.refused() }
            }
        default: refused()
        }
    }
    private func refused() {
        Self.say("fix microphone.access")
        leave("problem Allow Kalon in System Settings, Privacy & Security, Microphone, or choose another sound for recordings.", 1)
    }

    /// The film is closed and safe. With two sounds they become one track; whatever comes of that, there is a film.
    private func save(_ file: URL) {
        closed = true
        if let thumb = plan.thumb { Still.thumb(of: recording.film?.lastPicture, to: thumb) }
        guard plan.macSound, plan.microphone else { leave("saved \(file.path)") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { self.leave("saved \(file.path)") }
        Task { @MainActor in
            _ = await Mixing.oneTrack(file)
            leave("saved \(file.path)")
        }
    }

    private func choose() {
        switch plan.what {
        case .screen:
            let spot = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(spot, $0.frame, false) } ?? NSScreen.screens.first
            let id = screen?.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
            count(plan.countdown, .display(id))
        case .region, .window:
            // A screenshot's region is drawn anew each time, and leaves the one kept for films alone.
            picker.show(plan.what == .region ? .region : .window, shot: plan.shot, remember: plan.shot ? nil : plan.remember) { [weak self] target in
                guard let self else { return }
                guard let target else { leave("cancelled") }
                count(plan.countdown, target)
            }
        }
    }

    private func count(_ seconds: Int, _ target: Target) {
        guard seconds > 0 else { return plan.shot ? shoot(target) : record(target) }
        Self.say("count \(seconds)")
        if plan.announce == "outside" {
            notice.say(Self.warning(plan, seconds)) { [weak self] in self?.stop() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.count(seconds - 1, target) }
    }

    static func warning(_ plan: Plan, _ seconds: Int) -> String {
        plan.shot
            ? "Another program is taking a screenshot in \(seconds). Click here to cancel."
            : "Another program started a screen recording. It begins in \(seconds). Click here to cancel."
    }

    private func shoot(_ target: Target) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.leave("problem macOS sent no picture.", 1) }
        Task { @MainActor in
            exit(await Screenshot.run(plan, say: Self.say) { try await Screenshot.take(target, plan) })
        }
    }

    private func record(_ target: Target) {
        started = true
        if plan.announce != nil {
            notice.say("The screen is being recorded.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.notice.hide() }
        }
        recording.began = { Self.say("recording \($0.path)") }
        recording.ended = { [weak self] file, problem in
            DispatchQueue.main.async {
                if let problem { Self.say("problem \(problem)") }
                if let file {
                    self?.save(file)
                    return
                }
                // Stopped before there was anything is no fault.
                if problem == nil { self?.leave("cancelled") }
                exit(1)
            }
        }
        Task { @MainActor in
            do { try await recording.start(target, plan) } catch { leave("problem \(error.localizedDescription)", 1) }
        }
    }
}
