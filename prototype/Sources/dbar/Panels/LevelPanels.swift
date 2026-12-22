import SwiftUI

enum VolumePanel: PanelKind {
    static let name = "volume", needs: [Source] = [SoundSource.output]
    static func view(_: PanelRequest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            OutputLevel()
            DeviceList(sound: .output, icon: "hifispeaker")
            LinkRow("Microphone…", icon: "mic.fill", "panel.microphone")
        }
    }
}

enum BrightnessPanel: PanelKind {
    static let name = "brightness", needs: [Source] = [BrightnessSource.shared]
    static func view(_: PanelRequest) -> some View { BrightnessLevel() }
}

/// Which speaker or microphone to use. Hidden while there is only one.
struct DeviceList: View {
    @ObservedObject var sound: SoundSource
    let icon: String
    var body: some View {
        if sound.devices.count > 1 {
            VStack(spacing: 0) {
                ForEach(sound.devices) { device in
                    Row {
                        sound.use(device.id)
                    } label: {
                        HStack(spacing: 9) {
                            Symbol(name: icon, size: 12).frame(width: 20)
                            Text(device.name).lineLimit(1)
                            Spacer()
                            if device.id == sound.current { Symbol(name: "checkmark", size: 11) }
                        }
                    }
                }
            }.padding(.horizontal, -10)
        }
    }
}
