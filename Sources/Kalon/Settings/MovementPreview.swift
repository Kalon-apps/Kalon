import SwiftUI

/// The styles of movement to pick from, and under them a small bar whose panel opens and closes once in the chosen one.
struct MovementRow<Top: View>: View {
    let m: SettingsModel, setting: Setting, value: String, put: (String) -> Void
    @ViewBuilder let top: Top
    /// Each click plays it once. 0 is before the first.
    @State private var plays = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { top }
            Segments(options: setting.options, value: value) {
                put($0)
                plays += 1
            }
            MovementPreview(config: m.config, plays: plays)
                .frame(width: MovementStage.size.width, height: MovementStage.size.height).clipShape(RoundedRectangle(cornerRadius: 10))
                .onTapGesture { plays += 1 }.help("Click to see it again")
                .accessibilityElement().accessibilityLabel("Preview of the movement").accessibilityAddTraits(.isButton).accessibilityAction { plays += 1 }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MovementPreview: NSViewRepresentable {
    let config: Config, plays: Int
    func makeNSView(context _: Context) -> MovementStage { MovementStage() }
    func updateNSView(_ view: MovementStage, context _: Context) { view.play(plays, config) }
}

/// The panel here is the very one the bar opens, only small: the same outline, the same springs and the same times.
final class MovementStage: NSView {
    static let size = CGSize(width: 340, height: 170)
    private static let bar: CGFloat = 20
    private(set) var panel: PanelStage?
    private var played = 0
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_: NSRect) {
        NSColor(white: 0.5, alpha: 0.35).setFill()
        bounds.fill()
        Skin.theme.color(Skin.config.str("bar", "background")).setFill()
        NSRect(x: 0, y: bounds.height - Self.bar, width: bounds.width, height: Self.bar).fill()
    }
    /// Clicks are for the preview, not for what is drawn in it.
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? superview : nil }

    func play(_ number: Int, _ config: Config) {
        guard number != played else { return }
        played = number
        panel?.removeFromSuperview()
        let canvas = CGRect(x: 0, y: 0, width: Self.size.width, height: Self.size.height - Self.bar)
        let bar = CGRect(x: 0, y: canvas.maxY, width: canvas.width, height: Self.bar)
        var look = PanelLook(config, Theme(config: config))
        look.blur = false  // it would blur what is behind the window
        let new = PanelStage(frame: canvas, .init(PanelRequest(kind: "", anchor: .zero, bar: bar, edge: "top")), canvas: canvas, look) {}
        panel = new
        addSubview(new)
        moving(config) {
            new.show(AnyView(Sample()), at: CGRect(x: canvas.midX + 30, y: canvas.maxY, width: 24, height: Self.bar))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self, weak new] in
            guard let self, let new, new === panel else { return }
            moving(config) { new.leave {} }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak new] in new?.isHidden = true }
        }
    }
    /// Moves as panels would with this config, and leaves the window of the settings as it was.
    private func moving(_ config: Config, _ move: () -> Void) {
        let before = (Motion.pace, Motion.style, Motion.damping)
        Motion.use(config)
        move()
        (Motion.pace, Motion.style, Motion.damping) = before
    }
    private struct Sample: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 7) {
                Text("Sound").font(.system(size: 12, weight: .semibold))
                ForEach(["Speakers", "Headphones", "Display"], id: \.self) { name in
                    Text(name).font(.system(size: 11)).padding(.horizontal, 8).frame(width: 140, height: 20, alignment: .leading)
                        .background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 5))
                }
            }.foregroundStyle(ink("on_surface")).padding(10)
        }
    }
}
