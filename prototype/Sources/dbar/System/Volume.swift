import CoreAudio
import Foundation

/// Volume.
final class VolumeSource: Source {
    static let shared = VolumeSource()
    private var device = AudioObjectID(kAudioObjectUnknown), running = false
    private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.read() }
    private lazy var deviceChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.attach() }
    private static let level = AudioObjectPropertySelector(0x766D7663) // 'vmvc': the volume the keyboard keys change
    private func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    func start() {
        guard !running else { return }; running = true
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, deviceChanged); attach()
    }
    func stop() {
        guard running else { return }; running = false; detach()
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, deviceChanged)
    }
    private func detach() { for s in [Self.level, kAudioDevicePropertyMute] { var a = address(s); AudioObjectRemovePropertyListenerBlock(device, &a, .main, changed) } }
    private func attach() {
        detach()
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal), size = UInt32(4)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &device)
        for s in [Self.level, kAudioDevicePropertyMute] { var a = address(s); AudioObjectAddPropertyListenerBlock(device, &a, .main, changed) }
        read()
    }
    private func read() {
        var a = address(Self.level), v = Float(0), size = UInt32(4); AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v)
        var b = address(kAudioDevicePropertyMute), m = UInt32(0); size = 4; AudioObjectGetPropertyData(device, &b, 0, nil, &size, &m)
        Store.shared.volume = v; Store.shared.muted = m != 0; Store.shared.changed(.volume)
    }
    func set(_ v: Float) {
        var a = address(Self.level), v = max(0, min(1, v)); AudioObjectSetPropertyData(device, &a, 0, nil, 4, &v)
        if Store.shared.muted, v > 0 { mute(false) }
    }
    func mute(_ on: Bool) { var a = address(kAudioDevicePropertyMute), m = UInt32(on ? 1 : 0); AudioObjectSetPropertyData(device, &a, 0, nil, 4, &m) }
}
