import SwiftUI

/// Panel text in the bar's own font.
func face(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    let c = Skin.config!
    let f = c.root.get(["panel", "font"]) as? String ?? c.str("style", "font")
    let size = size * c.num("panel", "size") / 13
    if ["system", "mono", "rounded"].contains(f) {
        return .system(size: size, weight: weight, design: f == "mono" ? .monospaced : f == "rounded" ? .rounded : .default)
    }
    return .custom(f, size: size).weight(weight)
}

func ink(_ r: String) -> Color { Color(nsColor: Skin.theme.color(r)) }

struct Symbol: View {
    let name: String
    var size: CGFloat = 14
    var body: some View {
        if name == "bluetooth" {
            Image(nsImage: Icons.bluetooth(size, Skin.theme.color("on_surface")))
        } else {
            Image(systemName: name).font(.system(size: size, weight: .medium))
        }
    }
}

struct Row<L: View>: View {
    let action: () -> Void
    @ViewBuilder let label: L
    @State private var over = false
    var body: some View {
        Button(action: action) {
            label.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle())
        }
        .buttonStyle(.plain).background(over ? ink("on_surface/0.09") : .clear, in: RoundedRectangle(cornerRadius: 8)).onHover { over = $0 }
    }
}

struct Tile: View {
    let icon: String, title: String, detail: String, on: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if icon == "bluetooth" { Image(nsImage: Icons.bluetooth(15, Skin.theme.color(on ? "on_primary" : "on_surface"))) } else { Symbol(name: icon) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.semibold)
                    Text(detail).font(face(11)).opacity(0.75).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(10).frame(width: 136, height: 50).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(ink(on ? "on_primary" : "on_surface")).background(
            ink(on ? "primary" : "on_surface/0.08"), in: RoundedRectangle(cornerRadius: 11)
        )
        .accessibilityLabel(title).accessibilityValue(detail).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Slide: View {
    let value: Double
    var height: CGFloat = 8
    var live = true
    var label = ""
    var rest: Double? = nil  // not live, but also sets once when held still for this many seconds
    var moving: ((Double?) -> Void)? = nil  // the value under the finger, nil when let go
    let set: (Double) -> Void
    @State private var drag: Double?
    @State private var still: DispatchWorkItem?
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(ink("on_surface/0.14"))
                Capsule().fill(ink("primary")).frame(width: max(height, g.size.width * min(1, max(0, drag ?? value))))
            }.contentShape(Rectangle().inset(by: -8)).gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged {
                        let v = min(1, max(0, $0.location.x / g.size.width))
                        guard v != drag else { return }
                        drag = v
                        moving?(v)
                        if live { set(v) }
                        if let rest {
                            still?.cancel()
                            let w = DispatchWorkItem { set(v) }
                            still = w
                            DispatchQueue.main.asyncAfter(deadline: .now() + rest, execute: w)
                        }
                    }
                    .onEnded {
                        still?.cancel()
                        still = nil
                        set(min(1, max(0, $0.location.x / g.size.width)))
                        drag = nil
                        moving?(nil)
                    })
        }.frame(height: height)
            .accessibilityRepresentation { Slider(value: Binding(get: { value }, set: set), in: 0...1) { Text(label) } }
    }
}

struct Switch: View {
    let on: Bool
    var label = ""
    let action: () -> Void
    var body: some View {
        Capsule().fill(ink(on ? "primary" : "on_surface/0.18")).frame(width: 36, height: 21).overlay(alignment: on ? .trailing : .leading) {
            Circle().fill(ink(on ? "on_primary" : "surface")).padding(2.5)
        }
        .contentShape(Capsule()).onTapGesture(perform: action).animation(.snappy(duration: 0.2), value: on)
        .accessibilityRepresentation { Toggle(label, isOn: Binding(get: { on }, set: { _ in action() })) }
    }
}
