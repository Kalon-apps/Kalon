import SwiftUI

/// Pieces that several panels are made of.

extension View {
    /// As tall as it needs to be, up to what fits below the bar of any Mac. Anything longer scrolls, and shows for a moment that it does.
    func scrollsWhenTall() -> some View {
        ScrollView { self }.scrollIndicatorsFlash(onAppear: true).frame(maxHeight: 620).fixedSize(horizontal: false, vertical: true)
    }
}

/// Between the parts of a menu.
struct MenuLine: View {
    var body: some View { Rectangle().fill(ink("outline_variant")).frame(height: 1).padding(.vertical, 5).padding(.horizontal, 10) }
}

/// A name on the left and a quieter fact on the right.
struct Heading: View {
    let title: String, fact: String, strong: Bool
    init(_ title: String, _ fact: String, strong: Bool = true) {
        self.title = title
        self.fact = fact
        self.strong = strong
    }
    var body: some View {
        HStack {
            Text(title).fontWeight(strong ? .semibold : .regular)
            Spacer()
            Text(fact).foregroundStyle(ink("on_surface_variant")).monospacedDigit()
        }
    }
}
struct Fact: View {
    let title: String, fact: String
    init(_ title: String, _ fact: String) {
        self.title = title
        self.fact = fact
    }
    var body: some View {
        HStack {
            Text(title).foregroundStyle(ink("on_surface_variant"))
            Spacer()
            Text(fact).monospacedDigit().lineLimit(1)
        }
    }
}
/// A panel's title with its on and off switch.
struct SwitchHeading: View {
    let title: String, on: Bool, action: String
    var body: some View {
        HStack {
            Text(title).font(face(15, .semibold))
            Spacer()
            Switch(on: on, label: title) { Actions.perform(action) }
        }
    }
}
/// A row that does one thing, reaching to the panel's edges.
struct LinkRow: View {
    let title: String, action: () -> Void
    var icon: String?
    init(_ title: String, icon: String? = nil, _ action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }
    init(_ title: String, icon: String? = nil, _ name: String) { self.init(title, icon: icon) { Actions.perform(name) } }
    var body: some View {
        Row(action: action) {
            HStack {
                if let icon { Symbol(name: icon, size: 12).frame(width: 20) }
                Text(title)
            }
        }.padding(.horizontal, -10)
    }
}
/// A symbol and a slider under a heading: volume, brightness, microphone level.
struct LevelRow: View {
    let title: String, icon: String, level: Double, fact: String?
    var press: (() -> Void)?
    let set: (Double) -> Void
    var body: some View {
        VStack(spacing: 10) {
            Heading(title, fact ?? "\(Int((level * 100).rounded()))%")
            HStack(spacing: 10) {
                if let press {
                    Button(action: press) { Symbol(name: icon).frame(width: 22).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Mute")
                } else {
                    Symbol(name: icon).frame(width: 22)
                }
                Slide(value: level, label: title, set: set)
            }
        }
    }
}
struct OutputLevel: View {
    @ObservedObject var sound = SoundSource.output
    var body: some View {
        if let level = sound.level {
            LevelRow(
                title: "Volume", icon: sound.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", level: Double(level), fact: sound.muted ? "Muted" : nil,
                press: sound.toggleMute
            ) { sound.set(Float($0)) }
        } else {
            Heading("Volume", "Set on the device")
        }
    }
}
struct BrightnessLevel: View {
    @ObservedObject var screen = BrightnessSource.shared
    var body: some View {
        if let level = screen.level {
            LevelRow(title: "Brightness", icon: "sun.max.fill", level: Double(level), fact: nil) { screen.set(Float($0)) }
        } else {
            Text("This screen is dimmed with its own buttons.").foregroundStyle(ink("on_surface_variant"))
        }
    }
}
