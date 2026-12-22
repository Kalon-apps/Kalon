import SwiftUI

/// Which microphone, how loud, who is listening, and the voice options of that app.
enum MicrophonePanel: PanelKind {
    static let name = "microphone", needs: [Source] = [SoundSource.input, PrivacySource.shared], width: CGFloat? = 270
    static func view(_: PanelRequest) -> some View { Details() }

    struct Details: View {
        @ObservedObject var microphone = SoundSource.input
        @ObservedObject var privacy = PrivacySource.shared
        @ObservedObject var modes = VoiceModes.shared
        private var users: [String] { privacy.listening + (privacy.camera ? ["camera"] : []) }

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Microphone and camera").font(face(15, .semibold))
                inUse
                if let level = microphone.level {
                    LevelRow(
                        title: "Level", icon: microphone.muted ? "mic.slash.fill" : "mic.fill", level: Double(level), fact: microphone.muted ? "Muted" : nil,
                        press: microphone.toggleMute
                    ) { microphone.set(Float($0)) }
                }
                DeviceList(sound: .input, icon: "mic")
                voiceOptions
                VStack(spacing: 0) {
                    LinkRow("Who may use the microphone…", "microphone.access")
                    LinkRow("Who may use the camera…", "camera.access")
                }
            }.onAppear(perform: modes.refresh).onChange(of: users) { modes.refresh() }
        }
        /// One line for each app that is listening or watching right now.
        @ViewBuilder private var inUse: some View {
            let cameras = privacy.camera && privacy.watching.isEmpty ? ["An app"] : privacy.watching
            if privacy.listening.isEmpty, !privacy.camera, privacy.recording.isEmpty {
                Text("No app is using them").foregroundStyle(ink("on_surface_variant"))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(privacy.listening, id: \.self) { user($0, "mic.fill", "is listening") }
                    ForEach(cameras, id: \.self) { user($0, "video.fill", "sees the camera") }
                    ForEach(privacy.recording, id: \.self) { user($0, "rectangle.inset.filled.and.person.filled", "records the screen") }
                }
            }
        }
        private func user(_ app: String, _ icon: String, _ does: String) -> some View {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(ink("error")).frame(width: 22)
                Text(app).fontWeight(.semibold).lineLimit(1)
                Text(does).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
            }.accessibilityElement(children: .combine)
        }
        @ViewBuilder private var voiceOptions: some View {
            if modes.apps.isEmpty {
                Text(
                    modes.busy
                        ? "Reading the voice options…"
                        : privacy.listening.isEmpty ? "Voice Isolation appears here while an app is using the microphone." : "This app has no voice options."
                )
                .font(face(11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
            } else {
                Divider().overlay(ink("outline_variant"))
                ForEach(modes.apps) { app in ForEach(app.sections) { section in options(app.name, section) } }.opacity(modes.busy ? 0.5 : 1)
            }
        }
        private func options(_ app: String, _ section: VoiceModes.Section) -> some View {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(app).fontWeight(.semibold)
                    Spacer()
                    Text(section.title).font(face(11)).foregroundStyle(ink("on_surface_variant"))
                }
                VStack(spacing: 4) {
                    ForEach(section.choices) { choice in
                        Button {
                            modes.choose(app: app, section: section.title, choice: choice.name)
                        } label: {
                            HStack {
                                Text(choice.name)
                                Spacer()
                                if choice.on { Symbol(name: "checkmark", size: 11) }
                            }.padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(ink(choice.on ? "on_primary" : "on_surface")).background(
                            ink(choice.on ? "primary" : "on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }
}
