import SwiftUI

/// What is playing, how far it is, and the buttons to steer it.
enum MusicPanel: PanelKind {
    static let name = "music", needs: [Source] = [MusicSource.shared], width: CGFloat? = 300
    static func view(_: PanelRequest) -> some View { Details() }

    struct Details: View {
        /// A big cover above everything, for where there is room.
        var large = false
        @ObservedObject var source = MusicSource.shared
        var body: some View {
            if let song = source.song {
                VStack(spacing: 12) {
                    if large { sleeve(song) } else { heading(song) }
                    if song.length > 0 { progress(song) }
                    buttons(song)
                }.onAppear { source.read() }  // somebody may have jumped inside the song since
            } else {
                Text("Nothing is playing").foregroundStyle(ink("on_surface_variant"))
            }
        }
        private func heading(_ song: Song) -> some View {
            HStack(spacing: 12) {
                Button {
                    source.openApp()
                } label: {
                    cover(song.art)
                }.buttonStyle(.plain).accessibilityLabel("Open the player")
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).fontWeight(.semibold).lineLimit(2)
                    Text(song.artist).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        private func sleeve(_ song: Song) -> some View {
            VStack(spacing: 12) {
                Button {
                    source.openApp()
                } label: {
                    cover(song.art, 200)
                }.buttonStyle(.plain).accessibilityLabel("Open the player")
                VStack(spacing: 3) {
                    Text(song.title).font(face(16, .bold)).lineLimit(2).multilineTextAlignment(.center)
                    Text(song.artist).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
                }
            }.frame(maxWidth: .infinity)
        }
        private func cover(_ art: NSImage?, _ size: CGFloat = 64) -> some View {
            Group {
                if let art {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        ink("on_surface/0.08")
                        Symbol(name: "music.note", size: 22)
                    }
                }
            }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size > 100 ? Measure.card : Measure.inner))
        }
        private func progress(_ song: Song) -> some View {
            TimelineView(.animation(minimumInterval: 1, paused: !song.playing)) { tick in
                let now = song.position(at: tick.date)
                VStack(spacing: 5) {
                    Slide(value: now / song.length, height: 5, live: false, label: "Position") { source.seek(to: $0 * song.length) }
                    HStack {
                        Text(clock(now))
                        Spacer()
                        Text(clock(song.length))
                    }.font(face(11)).monospacedDigit().foregroundStyle(ink("on_surface_variant"))
                }
            }
        }
        private func buttons(_ song: Song) -> some View {
            HStack(spacing: 28) {
                button("backward.fill", 15, "Previous song", source.previous)
                Prompt(on: song.playing, action: source.toggle) { on, press in button(on ? "pause.fill" : "play.fill", 22, on ? "Pause" : "Play", press) }
                button("forward.fill", 15, "Next song", source.next)
            }
        }
        private func button(_ icon: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> some View {
            Button(action: action) { Symbol(name: icon, size: size).frame(width: 34, height: 30).contentShape(Rectangle()) }.buttonStyle(.plain)
                .accessibilityLabel(label)
        }
        private func clock(_ seconds: Double) -> String { "\(Int(seconds) / 60):" + String(format: "%02d", Int(seconds) % 60) }
    }
}
