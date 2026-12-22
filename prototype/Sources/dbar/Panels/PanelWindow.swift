import SwiftUI

final class PanelWindow: NSPanel { override var canBecomeKey: Bool { false } ; override func constrainFrameRect(_ r: NSRect, to: NSScreen?) -> NSRect { r } }

final class ClickThroughHost: NSHostingView<AnyView> { override func acceptsFirstMouse(for: NSEvent?) -> Bool { true } }

struct Blur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView { let v = NSVisualEffectView(); v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active; return v }
    func updateNSView(_: NSVisualEffectView, context: Context) {}
}

/// Opens one panel at a time, beside the widget that asked, on the inner side of the bar.
final class Panels {
    private var window: PanelWindow?, host: ClickThroughHost?, key = "", monitor: Any?, anchor = NSRect.zero, opening = false, latest = CGSize.zero
    private static let needs: [String: Set<Topic>] = ["music": [.music], "wifi": [.wifi], "bluetooth": [.bluetooth], "volume": [.volume], "microphone": [.privacy], "battery": [.battery], "brightness": [.brightness], "control": [.wifi, .bluetooth, .volume, .brightness, .music]]

    var isOpen: Bool { window != nil }
    func toggle(_ kind: String, from view: NSView?, widget: String?) {
        if kind == "script", Store.shared.scripts[widget ?? ""]?.panel.isEmpty ?? true { return }
        open(key: kind + (widget ?? ""), from: view, rect: view?.bounds ?? .zero) { AnyView(PanelBody(kind: kind, widget: widget ?? "")) }
        if window != nil { Sources.shared.borrow(Self.needs[kind] ?? []) }
    }
    func tray(_ item: TrayItem, from view: NSView, rect: NSRect) {
        if key == item.id { close(); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let entries = AX.menu(item.element)
            DispatchQueue.main.async {
                if entries.isEmpty { self.close(); AX.press(item.element) }      // no readable menu: let the app open its own window
                else { self.open(key: item.id, from: view, rect: rect) { AnyView(TrayMenu(name: item.name, entries: entries)) } }
            }
        }
    }

    private func open(key k: String, from view: NSView?, rect: NSRect, content: () -> AnyView) {
        let same = k == key; close(); if same { return }
        guard let bar = view?.window ?? AppDelegate.shared.bars.first?.window_ else { return }
        anchor = view.map { bar.convertToScreen($0.convert(rect, to: nil)) } ?? NSRect(x: bar.frame.midX, y: bar.frame.midY, width: 0, height: 0)
        let app = AppDelegate.shared!, c = app.config!
        let w = PanelWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = Skin.config.flag("panel", "shadow"); w.level = .popUpMenu; w.hidesOnDeactivate = false; w.title = "dbar panel"
        w.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenNone]
        let h = ClickThroughHost(rootView: AnyView(content()
            .font(face(13))
            .foregroundStyle(ink("on_surface")).padding(c.num("panel", "padding"))
            .background(ink(c.str("panel", "background")).opacity(c.num("panel", "background_opacity")), in: RoundedRectangle(cornerRadius: c.num("panel", "radius")))
            .background { if c.flag("panel", "blur") { Blur().clipShape(RoundedRectangle(cornerRadius: c.num("panel", "radius"))) } }.overlay(RoundedRectangle(cornerRadius: c.num("panel", "radius")).strokeBorder(ink(c.str("panel", "border")), lineWidth: c.num("panel", "border_width")))
            .fixedSize().onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.fit($0) }))
        w.contentView = h; window = w; host = h; key = k
        fit(h.fittingSize); w.alphaValue = 0
        let home = w.frame, step: CGFloat = 10
        let away = ["bottom": NSPoint(x: 0, y: -step), "left": NSPoint(x: -step, y: 0), "right": NSPoint(x: step, y: 0)][c.str("bar", "position")] ?? NSPoint(x: 0, y: step)
        w.setFrameOrigin(NSPoint(x: home.minX + away.x, y: home.minY + away.y)); w.orderFrontRegardless(); opening = true
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.18; $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1); w.animator().alphaValue = 1; w.animator().setFrame(home, display: true) }) { [weak self] in
            self?.opening = false; if self?.window === w { self.map { $0.fit($0.latest) } }
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
    }
    private func fit(_ s: CGSize) {
        latest = s
        guard let w = window, !opening, s.width > 1, let bar = AppDelegate.shared.bars.first(where: { $0.window_.frame.intersects(anchor.insetBy(dx: -1, dy: -1)) }) ?? AppDelegate.shared.bars.first else { return }
        let b = bar.window_.frame, v = bar.screen.frame.insetBy(dx: 8, dy: 8), gap = Skin.config.num("panel", "distance")
        var x = anchor.midX - s.width / 2, y = anchor.midY - s.height / 2
        switch bar.position { case "bottom": y = b.maxY + gap; case "left": x = b.maxX + gap; case "right": x = b.minX - gap - s.width; default: y = b.minY - gap - s.height }
        x = min(max(x, v.minX), v.maxX - s.width); y = min(max(y, v.minY), v.maxY - s.height)
        w.setFrame(NSRect(x: x, y: y, width: s.width, height: s.height), display: true); w.invalidateShadow()
    }
    func close() {
        if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; key = ""
        if let w = window { NSAnimationContext.runAnimationGroup({ $0.duration = 0.1; w.animator().alphaValue = 0 }) { w.orderOut(nil); w.contentView = nil } }
        window = nil; host = nil; opening = false; Sources.shared.borrow([])
    }
}
