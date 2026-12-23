import Combine
import SwiftUI

/// Shows something about sources: keeps them running while it is on screen, and draws again when one changes.
struct Live<Content: View>: View {
    @StateObject private var ear: Ear
    @ViewBuilder private let content: () -> Content
    init(_ sources: [Source], @ViewBuilder content: @escaping () -> Content) {
        _ear = StateObject(wrappedValue: Ear(sources))
        self.content = content
    }
    var body: some View { content() }

    private final class Ear: ObservableObject {
        private var links: [AnyCancellable] = [], keep: Keep?
        init(_ sources: [Source]) {
            keep = Keep(sources)
            links = sources.map { $0.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.objectWillChange.send() } }
        }
    }
}

/// A box around things that belong together.
struct PanelCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(13).frame(maxWidth: .infinity, alignment: .leading).background(ink("on_surface/0.05"), in: RoundedRectangle(cornerRadius: Measure.card))
    }
}
struct Caption: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View { Text(words).font(face(11, .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4) }
}

/// A thick slider with its symbol inside. Pressing the symbol mutes, where there is something to mute.
struct Pill: View {
    let icon: String, value: Double, label: String
    var quiet = false
    var picture: NSImage?
    var press: (() -> Void)?
    let set: (Double) -> Void
    @State private var held: Double?
    var body: some View {
        let now = held ?? value
        GeometryReader { box in
            let wide = box.size.width
            let high = box.size.height
            let filled = high + (wide - high) * min(1, max(0, now))
            ZStack(alignment: .leading) {
                Capsule().fill(ink("on_surface/0.1"))
                Capsule().fill(ink(quiet ? "on_surface/0.18" : "primary")).frame(width: filled)
                HStack {
                    Group { if let picture { Image(nsImage: picture).resizable().frame(width: 20, height: 20) } else { Symbol(name: icon, size: 14) } }.frame(
                        width: high, height: high
                    ).foregroundStyle(ink(quiet ? "on_surface" : "on_primary"))
                    Spacer()
                    Text("\(Int((now * 100).rounded()))%").font(face(11, .medium)).monospacedDigit().foregroundStyle(
                        ink(filled > wide - 14 && !quiet ? "on_primary" : "on_surface_variant")
                    ).padding(.trailing, 13)
                }
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    // A press that stays on the symbol is a click, not a drag to zero.
                    if press != nil, held == nil, drag.startLocation.x < high, abs(drag.translation.width) < 4 { return }
                    let new = min(1, max(0, (drag.location.x - high / 2) / (wide - high)))
                    if new != held {
                        held = new
                        set(new)
                    }
                }.onEnded { _ in
                    if held == nil { press?() }
                    held = nil
                })
        }
        .frame(height: 42)
        .accessibilityRepresentation { Slider(value: Binding(get: { value }, set: set), in: 0...1) { Text(label) } }
    }
}

/// One line with a switch.
struct SwitchRow: View {
    let icon: String, title: String
    var detail = ""
    let on: Bool, action: () -> Void
    var body: some View {
        HStack(spacing: 11) {
            Symbol(name: icon).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                if !detail.isEmpty { Text(detail).font(face(11)).foregroundStyle(ink("on_surface_variant")) }
            }
            Spacer(minLength: 8)
            Switch(on: on, label: title, action: action)
        }
    }
}

/// A round button with only a symbol.
struct IconButton: View {
    let icon: String, label: String
    var size: CGFloat = 13
    var on = false
    let action: () -> Void
    @State private var over = false
    init(_ icon: String, _ label: String, size: CGFloat = 13, on: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.size = size
        self.on = on
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Symbol(name: icon, size: size).frame(width: 32, height: 32).contentShape(Circle())
                .foregroundStyle(ink(on ? "on_primary" : "on_surface")).background(
                    ink(on ? "primary" : over ? "on_surface/0.14" : "on_surface/0.07"), in: Circle())
        }.buttonStyle(Pressed(depth: 0.9)).onHover { over = $0 }.animation(Animation(.fade), value: over)
            .help(label).accessibilityLabel(label)
    }
}

/// A line that rises and falls with a value over the last minute.
struct Graph: View {
    let values: [Double]
    var color = "primary"
    var body: some View {
        GeometryReader { box in
            let step = box.size.width / 30
            let start = box.size.width - step * CGFloat(max(0, values.count - 1))
            let line = Path { path in
                for (index, value) in values.enumerated() {
                    let spot = CGPoint(x: start + step * CGFloat(index), y: box.size.height * (1 - min(1, max(0, value))) * 0.94 + box.size.height * 0.03)
                    index == 0 ? path.move(to: spot) : path.addLine(to: spot)
                }
            }
            if values.count > 1 {
                Path { path in
                    path.addPath(line)
                    path.addLine(to: CGPoint(x: box.size.width, y: box.size.height))
                    path.addLine(to: CGPoint(x: start, y: box.size.height))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [ink(color).opacity(0.35), ink(color).opacity(0.02)], startPoint: .top, endPoint: .bottom))
                line.stroke(ink(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }.accessibilityHidden(true)
    }
}
