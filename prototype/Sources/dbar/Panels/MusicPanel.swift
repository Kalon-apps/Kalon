import SwiftUI

/// What is playing, how far it is, and the buttons to steer it.
enum MusicPanel: PanelKind {
    static let name = "music", needs: [Source] = [MusicSource.shared], width: CGFloat? = 300
    static func view(_: PanelRequest) -> some View { Details() }

    struct Details: View {
        @ObservedObject var source = MusicSource.shared
        var body: some View {
            if let song = source.song {
                VStack(spacing: 12) { heading(song); if song.length > 0 { progress(song) }; buttons(song) }
            } else { Text("Nothing is playing").foregroundStyle(ink("on_surface_variant")) }
        }
        private func heading(_ song: Song) -> some View {
            HStack(spacing: 12) {
                Button { source.openApp() } label: { cover(song.art) }.buttonStyle(.plain).accessibilityLabel("Open the player")
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).fontWeight(.semibold).lineLimit(2)
                    Text(song.artist).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        private func cover(_ art: NSImage?) -> some View {
            Group {
                if let art { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) } else { ZStack { ink("on_surface/0.08"); Symbol(name: "music.note", size: 22) } }
            }.frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 9))
        }
        private func progress(_ song: Song) -> some View {
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                let now = song.position(at: tick.date)
                VStack(spacing: 5) {
                    Slide(value: now / song.length, height: 5, live: false, label: "Position") { source.seek(to: $0 * song.length) }
                    HStack { Text(clock(now)); Spacer(); Text(clock(song.length)) }.font(face(11)).monospacedDigit().foregroundStyle(ink("on_surface_variant"))
                }
            }
        }
        private func buttons(_ song: Song) -> some View {
            HStack(spacing: 28) {
                button("backward.fill", 15, "Previous song", source.previous)
                button(song.playing ? "pause.fill" : "play.fill", 22, song.playing ? "Pause" : "Play", source.toggle)
                button("forward.fill", 15, "Next song", source.next)
            }
        }
        private func button(_ icon: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> some View {
            Button(action: action) { Symbol(name: icon, size: size).frame(width: 34, height: 30).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(label)
        }
        private func clock(_ seconds: Double) -> String { "\(Int(seconds) / 60):" + String(format: "%02d", Int(seconds) % 60) }
    }
}
