import SwiftUI

struct MusicPanel: View {
    @ObservedObject var s: Store
    func time(_ t: Double) -> String { "\(Int(t) / 60):" + String(format: "%02d", Int(t) % 60) }
    var body: some View {
        if let m = s.music {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Group { if let a = m.art { Image(nsImage: a).resizable().aspectRatio(contentMode: .fill) } else { ZStack { ink("on_surface/0.08"); Symbol(name: "music.note", size: 22) } } }
                        .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 9)).onTapGesture { Actions.perform("music.open") }
                    VStack(alignment: .leading, spacing: 3) { Text(m.title).fontWeight(.semibold).lineLimit(2); Text(m.artist).foregroundStyle(ink("on_surface_variant")).lineLimit(1) }
                    Spacer(minLength: 0)
                }
                if m.duration > 0 {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        VStack(spacing: 5) {
                            Slide(value: m.position(t.date) / m.duration, height: 5, live: false) { MusicSource.seek($0 * m.duration) }
                            HStack { Text(time(m.position(t.date))); Spacer(); Text(time(m.duration)) }.font(face(11)).monospacedDigit().foregroundStyle(ink("on_surface_variant"))
                        }
                    }
                }
                HStack(spacing: 28) {
                    ForEach([("backward.fill", "music.previous", 15.0), (m.playing ? "pause.fill" : "play.fill", "music.toggle", 22.0), ("forward.fill", "music.next", 15.0)], id: \.1) { i in
                        Button { Actions.perform(i.1) } label: { Symbol(name: i.0, size: i.2).frame(width: 34, height: 30).contentShape(Rectangle()) }.buttonStyle(.plain)
                    }
                }
            }
        } else { Text("Nothing is playing").foregroundStyle(ink("on_surface_variant")) }
    }
}
