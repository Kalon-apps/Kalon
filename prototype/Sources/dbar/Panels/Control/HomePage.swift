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
    @ViewBuilder private func card(_ card: HomeCard) -> some View {
        switch card {
        case .me: Me()
        case .shortcuts: Shortcuts(list: choice.shortcuts, labels: choice.labels, go: go)
        case .levels: Live([SoundSource.output, BrightnessSource.shared]) { Levels() }
        case .music: Live([MusicSource.shared]) { NowPlaying(go: go) }
        case .day: Live([WeatherSource.shared]) { Day(go: go) }
        }
    }

    /// Who is using this Mac, and the ways out.
    private struct Me: View {
        var body: some View {
            HStack(spacing: 12) {
                Group {
                    if let picture = Person.picture {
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
                IconButton("lock.fill", "Lock the screen") { Actions.perform("session.lock") }
                IconButton("gearshape.fill", "Settings of the bar") { Actions.perform("settings.control") }
                IconButton("power", "Sleep, restart, shut down") { Actions.perform("panel.session") }
            }
        }
    }
    private struct Levels: View {
        @ObservedObject var sound = SoundSource.output
        @ObservedObject var screen = BrightnessSource.shared
        var body: some View {
            VStack(spacing: 8) {
                if let level = sound.level {
                    Pill(
                        icon: sound.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", value: Double(level), label: "Volume", quiet: sound.muted,
                        press: sound.toggleMute
                    ) { sound.set(Float($0)) }
                }
                Pill(icon: "sun.max.fill", value: Double(screen.level), label: "Brightness") { screen.set(Float($0)) }
            }
        }
    }
    /// The song over its own blurred cover.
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
                            }.frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(song.title).fontWeight(.semibold).lineLimit(1)
                                Text(song.artist).font(face(12)).opacity(0.75).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Open the music page")
                    IconButton("backward.fill", "Previous song", size: 12, action: source.previous)
                    IconButton(song.playing ? "pause.fill" : "play.fill", song.playing ? "Pause" : "Play", size: 15, on: true, action: source.toggle)
                    IconButton("forward.fill", "Next song", size: 12, action: source.next)
                }
                .padding(12).background {
                    ZStack {
                        ink("on_surface/0.05")
                        if let art = song.art { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill).blur(radius: 34, opaque: true).opacity(0.28) }
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }
    private struct Day: View {
        let go: ControlPage.Go
        @ObservedObject var source = WeatherSource.shared
        var body: some View {
            HStack(spacing: 12) {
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
                            Text("\(Int(now.degrees.rounded()))°  \(look.words)").fontWeight(.semibold).lineLimit(1)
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
                    }.frame(height: 34)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
}

/// The picture of the person's macOS account.
private enum Person {
    static let picture: NSImage? = {
        let find = Process()
        let out = Pipe()
        find.executableURL = URL(fileURLWithPath: "/usr/bin/dscl")
        find.arguments = [".", "-read", "/Users/" + NSUserName(), "JPEGPhoto"]
        find.standardOutput = out
        find.standardError = FileHandle.nullDevice
        guard (try? find.run()) != nil else { return nil }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").dropFirst().joined()
        var bytes = Data()
        var half: UInt8?
        for letter in text.utf8 {
            guard let digit = Character(UnicodeScalar(letter)).hexDigitValue else { continue }
            if let first = half {
                bytes.append(first << 4 | UInt8(digit))
                half = nil
            } else {
                half = UInt8(digit)
            }
        }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let small = CGImageSourceCreateThumbnailAtIndex(
                source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96] as CFDictionary)
        else { return nil }
        return NSImage(cgImage: small, size: NSSize(width: 48, height: 48))
    }()
}
