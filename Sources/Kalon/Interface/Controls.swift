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

/// The few measures everything in a panel shares.
enum Measure {
    static let card: CGFloat = 16, inner: CGFloat = 11, gap: CGFloat = 10
}
extension Animation {
    init(_ motion: Motion) {
        self = Motion.still ? .linear(duration: 0.12) : .timingCurve(motion.x1, motion.y1, motion.x2, motion.y2, duration: motion.seconds)
    }
}
/// Gives a little under the finger.
struct Pressed: ButtonStyle {
    var depth = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !Motion.still ? depth : 1).animation(Animation(.quickPlace), value: configuration.isPressed)
    }
}

func ink(_ r: String) -> Color { Color(nsColor: Skin.theme.color(r)) }

struct Symbol: View {
    let name: String
    var size: CGFloat = 14
    static func exists(_ name: String) -> Bool {
        name == "bluetooth" || name == OwnPicture.word || NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }
    var body: some View {
        if name == "bluetooth" {
            Image(nsImage: Icons.bluetooth(size, .black)).renderingMode(.template)
        } else if name == OwnPicture.word, let mark = OwnPicture.mark(name) {
            Image(nsImage: mark).resizable().renderingMode(.template).frame(width: size * 1.3, height: size * 1.3)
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

struct Slide: View {
    let value: Double
    var height: CGFloat = 8
    var live = true
    var label = ""
    var color = "primary"
    var rest: Double? = nil  // not live, but also sets once when held still for this many seconds
    var moving: ((Double?) -> Void)? = nil  // the value under the finger, nil when let go
    let set: (Double) -> Void
    @State private var drag: Double?
    @State private var still: DispatchWorkItem?
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(ink("on_surface/0.14"))
                Capsule().fill(ink(color)).frame(width: max(height, g.size.width * min(1, max(0, drag ?? value))))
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

/// Something that is on or off, or one of a few. It shows what was asked for from the moment of the press, and then what the Mac says
/// it is: a radio takes a second, and a switch that waits for it feels broken. Nothing heard for a while means that it did not work.
struct Prompt<Value: Equatable, Content: View>: View {
    static var patience: Double { 2.5 }
    let now: Value, action: (Value) -> Void
    @ViewBuilder let content: (_ now: Value, _ ask: @escaping (Value) -> Void) -> Content
    @State private var asked: Value?
    @State private var presses = 0
    init(now: Value, action: @escaping (Value) -> Void, @ViewBuilder content: @escaping (_ now: Value, _ ask: @escaping (Value) -> Void) -> Content) {
        (self.now, self.action, self.content) = (now, action, content)
    }
    var body: some View {
        content(asked ?? now) {
            asked = $0
            presses += 1
            action($0)
        }
        .onChange(of: now) { if now == asked { asked = nil } }
        .task(id: presses) {
            guard presses > 0, (try? await Task.sleep(for: .seconds(Self.patience))) != nil else { return }
            asked = nil
        }
    }
}
extension Prompt where Value == Bool {
    init(on: Bool, action: @escaping () -> Void, @ViewBuilder content: @escaping (_ on: Bool, _ press: @escaping () -> Void) -> Content) {
        self.init(now: on, action: { _ in action() }) { on, ask in content(on) { ask(!on) } }
    }
}
struct Switch: View {
    let on: Bool
    var label = ""
    let action: () -> Void
    var body: some View { Prompt(on: on, action: action) { on, press in drawn(on, press) } }
    private func drawn(_ on: Bool, _ action: @escaping () -> Void) -> some View {
        Capsule().fill(ink(on ? "primary" : "on_surface/0.18")).frame(width: 36, height: 21).overlay(alignment: on ? .trailing : .leading) {
            Circle().fill(ink(on ? "on_primary" : "surface")).padding(2.5)
        }
        .contentShape(Capsule()).onTapGesture(perform: action).animation(.snappy(duration: 0.2), value: on)
        .accessibilityRepresentation { Toggle(label, isOn: Binding(get: { on }, set: { _ in action() })) }
    }
}
