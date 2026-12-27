import CoreAudio

struct SoundDevice: Identifiable, Equatable { let id: AudioObjectID, name: String }

/// One end of the sound system: what you hear (`output`) or what hears you (`input`).
/// Knows the devices, which one is in use, how loud it is and whether it is muted.
final class SoundSource: Source {
    static let output = SoundSource(kAudioObjectPropertyScopeOutput, kAudioHardwarePropertyDefaultOutputDevice)
    static let input = SoundSource(kAudioObjectPropertyScopeInput, kAudioHardwarePropertyDefaultInputDevice)

    @Published private(set) var devices: [SoundDevice] = []
    @Published private(set) var current = AudioObjectID(kAudioObjectUnknown)
    /// 0 to 1, or nil for a device without its own volume, such as most screens.
    @Published private(set) var level: Float?
    @Published private(set) var muted = false

    private let scope: AudioObjectPropertyScope, chosen: AudioObject.Property, volume: AudioObject.Property, mute: AudioObject.Property
    private var system: [AudioListener] = [], device: [AudioListener] = []

    private init(_ scope: AudioObjectPropertyScope, _ chosen: AudioObjectPropertySelector) {
        self.scope = scope
        self.chosen = .init(chosen)
        volume = .init(0x766D_7663, scope)  // 'vmvc': the volume the keyboard keys and System Settings change
        mute = .init(kAudioDevicePropertyMute, scope)
    }

    /// The first question to the sound system takes a while, whichever it is.
    static func wake() { _ = AudioObject.system.get(output.chosen, like: AudioObjectID(0)) }

    override func start() {
        system = [
            AudioObject.system.listen(chosen) { [weak self] in self?.follow() },
            AudioObject.system.listen(.init(kAudioHardwarePropertyDevices)) { [weak self] in self?.list() },
        ]
        list()
        follow()
    }
    override func stop() {
        system = []
        device = []
    }

    func use(_ id: AudioObjectID) { AudioObject.system.set(chosen, to: id) }
    func set(_ new: Float) {
        let device = AudioObject(id: current)
        device.set(volume, to: max(0, min(1, new)))
        if muted, new > 0 { device.set(mute, to: UInt32(0)) }
    }
    func nudge(_ step: Float) { set((level ?? 0) + step) }
    func toggleMute() { AudioObject(id: current).set(mute, to: UInt32(muted ? 0 : 1)) }

    /// Listens to the device in use now.
    private func follow() {
        current = AudioObject.system.get(chosen, like: AudioObjectID(0)) ?? 0
        let now = AudioObject(id: current)
        device = [volume, mute].map { now.listen($0) { [weak self] in self?.read() } }
        read()
        changed()
    }
    private func read() {
        let now = AudioObject(id: current)
        let new = (now.get(volume, like: Float(0)), now.flag(mute) ?? false)
        guard new != (level, muted) else { return }
        (level, muted) = new
        changed()
    }
    private func list() { devices = found() }
    /// The devices there are now.
    func found() -> [SoundDevice] {
        AudioObject.system.objects(.init(kAudioHardwarePropertyDevices)).compactMap { device in
            guard !device.objects(.init(kAudioDevicePropertyStreams, scope)).isEmpty, device.flag(.init(kAudioDevicePropertyIsHidden)) != true,
                let name = device.text(.init(kAudioObjectPropertyName)), !name.hasPrefix("CADefaultDevice")
            else { return nil }
            return SoundDevice(id: device.id, name: name)
        }
    }
}
