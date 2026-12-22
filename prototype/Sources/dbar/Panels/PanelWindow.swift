import SwiftUI

/// One panel on screen: beside the widget that asked, on the inner side of the bar.
final class PanelWindow: NSPanel {
    private let request: PanelRequest, distance: CGFloat
    private var opening = true, wanted = CGSize.zero

    init(_ request: PanelRequest, content: AnyView) {
        self.request = request
        distance = Skin.config.num("panel", "distance")
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "dbar panel"
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        level = .popUpMenu
        hasShadow = Skin.theme.shadow("panel", Skin.config)
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        becomesKeyOnlyIfNeeded = true
        Rehearsal.hide(self)
        let host = Host(
            rootView: AnyView(content.modifier(PanelSurface()).fixedSize().onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.fit($0) }))
        contentView = host
        fit(host.fittingSize)
        fadeIn()
    }
    /// Only a text field makes it take the keyboard, so typing elsewhere goes on undisturbed.
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frame: NSRect, to: NSScreen?) -> NSRect { frame }
    private final class Host: NSHostingView<AnyView> { override func acceptsFirstMouse(for: NSEvent?) -> Bool { true } }

    private func place(_ size: CGSize) -> NSRect {
        let bar = request.bar
        let anchor = request.anchor
        let screen = (NSScreen.screens.first { $0.frame.intersects(bar) } ?? NSScreen.main)?.frame.insetBy(dx: 8, dy: 8) ?? .zero
        var spot = NSPoint(x: anchor.midX - size.width / 2, y: anchor.midY - size.height / 2)
        switch request.edge {
        case "bottom": spot.y = bar.maxY + distance
        case "left": spot.x = bar.maxX + distance
        case "right": spot.x = bar.minX - distance - size.width
        default: spot.y = bar.minY - distance - size.height
        }
        return NSRect(
            x: max(screen.minX, min(spot.x, screen.maxX - size.width)), y: max(screen.minY, min(spot.y, screen.maxY - size.height)), width: size.width,
            height: size.height)
    }
    private func fit(_ size: CGSize) {
        wanted = size
        guard size.width > 1, !opening || !isVisible else { return }
        setFrame(place(size), display: true)
        invalidateShadow()
    }
    private func fadeIn() {
        let home = frame
        let step: CGFloat = 10
        let from =
            ["bottom": NSPoint(x: 0, y: -step), "left": NSPoint(x: -step, y: 0), "right": NSPoint(x: step, y: 0)][request.edge] ?? NSPoint(x: 0, y: step)
        alphaValue = 0
        setFrameOrigin(NSPoint(x: home.minX + from.x, y: home.minY + from.y))
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.18
            $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            animator().alphaValue = 1
            animator().setFrame(home, display: true)
        }) { [weak self] in
            if let self {
                opening = false
                fit(wanted)
            }
        }
    }
    func fadeOut() {
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.1
            animator().alphaValue = 0
        }) {
            self.orderOut(nil)
            self.contentView = nil
        }
    }
}

/// The panel's own box, with the person's colours, corners and font.
private struct PanelSurface: ViewModifier {
    func body(content: Self.Content) -> some View {
        let config = Skin.config!
        let shape = RoundedRectangle(cornerRadius: config.num("panel", "radius"))
        content.font(face(13)).foregroundStyle(ink("on_surface")).padding(config.num("panel", "padding"))
            .background(ink(config.str("panel", "background")).opacity(config.num("panel", "background_opacity")), in: shape)
            .background { if config.flag("panel", "blur") { Glass().clipShape(shape) } }
            .overlay(shape.strokeBorder(ink(config.str("panel", "border")), lineWidth: config.num("panel", "border_width")))
    }
    private struct Glass: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .hudWindow
            view.blendingMode = .behindWindow
            view.state = .active
            return view
        }
        func updateNSView(_: NSVisualEffectView, context: Context) {}
    }
}
