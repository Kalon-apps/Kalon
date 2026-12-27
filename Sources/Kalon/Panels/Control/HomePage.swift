import SwiftUI

/// What the first page of the control center can show, from top to bottom in the person's order.
enum HomeCard: String {
    case me, shortcuts, levels, music, day
    var about: (title: String, icon: String) {
        switch self {
        case .me: ("You", "person.crop.circle")
        case .shortcuts: ("Buttons", "square.grid.3x2")
        case .levels: ("Volume and brightness", "slider.horizontal.below.sun.max")
        case .music: ("Music", "music.note")
        case .day: ("Date and weather", "calendar")
        }
    }
}

struct HomePage: View {
    let choice: ControlPanel.Choice, go: ControlPage.Go
    var body: some View { ForEach(choice.cards, id: \.self) { card($0) } }
    private var hasButtons: Bool { choice.cards.contains(.shortcuts) }
    @ViewBuilder private func card(_ card: HomeCard) -> some View {
        switch card {
        case .me: Me(canEdit: hasButtons)
        case .shortcuts:
            Shortcuts(go: go)
            // Otherwise it is beside the other ways out.
            if !choice.cards.contains(.me) { IconButton("pencil", "Edit Buttons") { ControlButtons.shared.editing = true }.frame(maxWidth: .infinity, alignment: .trailing) }
        case .levels: Live([SoundSource.output, BrightnessSource.shared]) { Levels() }
        case .music: Live([MusicSource.shared]) { NowPlaying(go: go) }
        case .day: Live([WeatherSource.shared]) { Day(go: go) }
        }
    }

    /// Who is using this Mac, and the ways out.
    private struct Me: View {
        let canEdit: Bool
        @ObservedObject private var person = Person.shared
        var body: some View {
            HStack(spacing: 12) {
                Group {
                    if let picture = person.picture {
                        Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            ink("primary")
                            Text(NSFullUserName().prefix(1)).font(face(18, .bold)).foregroundStyle(ink("on_primary"))
                        }
                    }
                }
                .frame(width: 44, height: 44).clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(NSFullUserName()).font(face(15, .semibold)).lineLimit(1)
                    Text("On for " + SystemSource.started.spokenUptime).font(face(11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
                }
                Spacer(minLength: 0)
                if canEdit { IconButton("pencil", "Edit Buttons") { ControlButtons.shared.editing = true } }
                IconButton("lock.fill", "Lock the screen") { Actions.perform("session.lock") }
                IconButton("gearshape.fill", "Kalon Settings") { Actions.perform("settings.control") }
                IconButton("power", "Sleep, restart, shut down") { Actions.perform("panel.session") }
            }
        }
    }
    private struct Levels: View {
        @ObservedObject var sound = SoundSource.output
        @ObservedObject var screen = BrightnessSource.shared
        var body: some View {
            HStack(spacing: Measure.gap) {
                if let level = sound.level {
                    Pill(
                        icon: sound.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", value: Double(level), label: "Volume", quiet: sound.muted,
                        press: sound.toggleMute
                    ) { sound.set(Float($0)) }
                }
                if let level = screen.level { Pill(icon: "sun.max.fill", value: Double(level), label: "Brightness") { screen.set(Float($0)) } }
            }
        }
    }
    private struct NowPlaying: View {
        let go: ControlPage.Go
        @ObservedObject var source = MusicSource.shared
        var body: some View {
            if let song = source.song {
                HStack(spacing: 12) {
                    Button {
                        go("music")
                    } label: {
                        HStack(spacing: 12) {
                            Group {
                                if let art = song.art {
                                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                                } else {
                                    ZStack {
                                        ink("on_surface/0.08")
                                        Symbol(name: "music.note", size: 18)
                                    }
                                }
                            }.frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: Measure.inner))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(song.title).fontWeight(.semibold).lineLimit(1)
                                Text(song.artist).font(face(12)).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Open the music page")
                    IconButton("backward.fill", "Previous song", size: 12, action: source.previous)
                    Prompt(on: song.playing, action: source.toggle) { on, press in
                        IconButton(on ? "pause.fill" : "play.fill", on ? "Pause" : "Play", size: 15, on: true, action: press)
                    }
                    IconButton("forward.fill", "Next song", size: 12, action: source.next)
                }
                .padding(13).background(ink("on_surface/0.05"), in: RoundedRectangle(cornerRadius: Measure.card))
            }
        }
    }
    private struct Day: View {
        let go: ControlPage.Go
        @ObservedObject var source = WeatherSource.shared
        var body: some View {
            HStack(spacing: Measure.gap) {
                part("calendar") {
                    Text(Date().formatted(.dateTime.day())).font(face(26, .bold)).foregroundStyle(ink("primary"))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Date().formatted(.dateTime.weekday(.wide))).fontWeight(.semibold)
                        Text(Date().formatted(.dateTime.month(.wide))).font(face(11)).foregroundStyle(ink("on_surface_variant"))
                    }
                }
                if let now = source.weather {
                    let look = Weather.look(now.code, day: now.isDay)
                    part("weather") {
                        Image(systemName: look.icon).symbolRenderingMode(.hierarchical).font(.system(size: 24)).foregroundStyle(ink("primary"))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(Int(now.degrees.rounded()))° \(look.words)").fontWeight(.semibold).lineLimit(1)
                            Text(now.place).font(face(11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
                        }
                    }
                }
            }
        }
        private func part(_ page: String, @ViewBuilder _ content: () -> some View) -> some View {
            let content = content()
            return Button {
                go(page)
            } label: {
                PanelCard {
                    HStack(spacing: 11) {
                        content
                        Spacer(minLength: 0)
                    }.frame(height: 38)
                }.contentShape(Rectangle())
            }.buttonStyle(Pressed(depth: 0.98))
        }
    }
}

/// The picture of the person's macOS account. Asked for once, and never waited for.
private final class Person: ObservableObject {
    static let shared = Person()
    @Published private(set) var picture: NSImage?
    private init() {
        run("/usr/bin/dscl", [".", "-read", "/Users/" + NSUserName(), "JPEGPhoto"]) { [weak self] said in
            DispatchQueue.global().async {
                let small = Self.bytes(said).flatMap { NSImage.thumbnail($0, pixels: 96) }
                DispatchQueue.main.async { self?.picture = small }
            }
        }
    }
    /// It is written as "JPEGPhoto:", and then as pairs of digits.
    private static func bytes(_ said: Data) -> Data? { said.firstIndex(of: 10).map { Data(pairsOfDigits: said[$0...]) } }
}

extension Data {
    /// "48 69" are two bytes. Whatever is no digit is passed over.
    init(pairsOfDigits text: Data) {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.count / 2)
        var half: UInt8?
        for letter in text {
            let digit: UInt8
            switch letter {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): digit = letter - UInt8(ascii: "0")
            case UInt8(ascii: "a")...UInt8(ascii: "f"): digit = letter - UInt8(ascii: "a") + 10
            case UInt8(ascii: "A")...UInt8(ascii: "F"): digit = letter - UInt8(ascii: "A") + 10
            default: continue
            }
            if let first = half { bytes.append(first << 4 | digit) }
            half = half == nil ? digit : nil
        }
        self.init(bytes)
    }
}
