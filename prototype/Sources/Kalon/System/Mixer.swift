import CoreAudio
import Foundation

/// The helper program that turns single apps down: `kalon --mixer`. It gets {"path of the app": level} as a line, and ends with the bar.
///
/// macOS has no volume for each app. It does let a program take an app's sound before it reaches the speakers, so this takes it,
/// makes it quieter, and plays it on the device in use.
final class Mixer {
    private var levels: [String: Float] = [:], taps: [String: AppTap] = [:], listeners: [AudioListener] = [], waiting: DispatchWorkItem?, buffer = Data()

    static func main() -> Never {
        let mixer = Mixer()
        let input = FileHandle.standardInput
        guard SoundPermission.state == .granted else { exit(0) }
        input.readabilityHandler = { pipe in
            let data = pipe.availableData
            DispatchQueue.main.async {
                if data.isEmpty {
                    mixer.taps = [:]
                    exit(0)
                }
                mixer.receive(data)
            }
        }
        mixer.listeners = [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyProcessObjectList].map {
            AudioObject.system.listen(.init($0)) { mixer.soon() }
        }
        dispatchMain()
    }
    private func receive(_ data: Data) {
        buffer += data
        while let end = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer.removeSubrange(...end)
            if let new = try? JSONDecoder().decode([String: Float].self, from: line) {
                levels = new
                update()
            }
        }
    }
    /// A burst of changes, such as headphones arriving, counts as one.
    private func soon() {
        waiting?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.update() }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }
    private func update() {
        let members = AppVolumeSource.members()
        let device = AudioObject.system.get(.init(kAudioHardwarePropertyDefaultOutputDevice), like: AudioObjectID(0)) ?? 0
        for (app, tap) in taps where levels[app] == nil || tap.members != members[app] || tap.device != device { taps[app] = nil }
        for (app, level) in levels {
            if let tap = taps[app] { tap.level = level } else if let objects = members[app] { taps[app] = AppTap(objects, device, level) }
        }
    }
}

/// One app's sound on its way through. Letting go of it gives the app its own sound back.
private final class AppTap {
    let members: [AudioObject], device: AudioObjectID
    var level: Float {
        get { gain.wanted.pointee }
        set { gain.wanted.pointee = newValue }
    }
    private let gain: Gain
    private var tap = AudioObjectID(0), group = AudioObjectID(0), work: AudioDeviceIOProcID?

    init?(_ members: [AudioObject], _ device: AudioObjectID, _ level: Float) {
        self.members = members
        self.device = device
        gain = Gain(level)
        guard let output = AudioObject(id: device).text(.init(kAudioDevicePropertyDeviceUID)) else { return nil }
        let wish = CATapDescription(stereoMixdownOfProcesses: members.map(\.id))
        wish.muteBehavior = .mutedWhenTapped
        wish.isPrivate = true
        guard AudioHardwareCreateProcessTap(wish, &tap) == noErr else { return nil }
        let recipe: Table = [
            kAudioAggregateDeviceNameKey: "Kalon volume", kAudioAggregateDeviceUIDKey: "dev.kalon.volume." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: output, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: wish.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        guard AudioHardwareCreateAggregateDevice(recipe as CFDictionary, &group) == noErr else { return nil }
        let gain = gain
        guard AudioDeviceCreateIOProcIDWithBlock(&work, group, nil, { _, input, _, output, _ in gain.pass(input, output) }) == noErr,
            AudioDeviceStart(group, work) == noErr
        else { return nil }
    }
    deinit {
        if group != 0 {
            if let work {
                AudioDeviceStop(group, work)
                AudioDeviceDestroyIOProcID(group, work)
            }
            AudioHardwareDestroyAggregateDevice(group)
        }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
    }
}

/// Copies sound from one place to another at a level. Runs on the sound system's own thread, where waiting or asking for memory would crackle.
final class Gain {
    let wanted = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let now = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    init(_ level: Float) {
        wanted.initialize(to: level)
        now.initialize(to: level)
    }
    deinit {
        wanted.deallocate()
        now.deallocate()
    }

    func pass(_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>) {
        let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let to = UnsafeMutableAudioBufferListPointer(output)
        for buffer in to { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
        // The device's own microphone, if it has one, comes first. The app is the last.
        guard let source = from.last, let samples = source.mData?.assumingMemoryBound(to: Float.self), source.mNumberChannels > 0 else { return }
        // The app's sound always has two channels: side by side in one buffer, or in the last two.
        let apart = source.mNumberChannels == 1 && from.count > 1 && from[from.count - 2].mNumberChannels == 1
        let first = apart ? from[from.count - 2].mData?.assumingMemoryBound(to: Float.self) ?? samples : samples
        let wide = Int(source.mNumberChannels)
        let frames = Int(source.mDataByteSize) / 4 / wide
        let start = now.pointee
        let end = wanted.pointee
        var channel = 0
        for buffer in to {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let across = Int(buffer.mNumberChannels)
            let room = min(frames, Int(buffer.mDataByteSize) / 4 / max(1, across))
            for side in 0..<across where channel + side < 2 {
                let take = min(channel + side, wide - 1)
                let samples = channel + side == 0 ? first : samples
                // A sudden jump in level is heard as a click, so it slides there within one round.
                for frame in 0..<room {
                    data[frame * across + side] = samples[frame * wide + take] * (start + (end - start) * Float(frame) / Float(max(1, room)))
                }
            }
            channel += across
        }
        now.pointee = end
    }
}
