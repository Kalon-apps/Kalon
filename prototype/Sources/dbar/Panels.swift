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

/// Panel text in the bar's own font.
func face(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    let c = Skin.config!, f = c.root.get(["panel", "font"]) as? String ?? c.str("style", "font"), size = size * c.num("panel", "size") / 13
    if ["system", "mono", "rounded"].contains(f) { return .system(size: size, weight: weight, design: f == "mono" ? .monospaced : f == "rounded" ? .rounded : .default) }
    return .custom(f, size: size).weight(weight)
}
func ink(_ r: String) -> Color { Color(nsColor: Skin.theme.color(r)) }

struct Symbol: View {
    let name: String; var size: CGFloat = 14
    var body: some View { if name == "bluetooth" { Image(nsImage: Icons.bluetooth(size, Skin.theme.color("on_surface"))) } else { Image(systemName: name).font(.system(size: size, weight: .medium)) } }
}
struct Row<L: View>: View {
    let action: () -> Void; @ViewBuilder let label: L; @State private var over = false
    var body: some View {
        Button(action: action) { label.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle()) }
            .buttonStyle(.plain).background(over ? ink("on_surface/0.09") : .clear, in: RoundedRectangle(cornerRadius: 8)).onHover { over = $0 }
    }
}
struct Tile: View {
    let icon: String, title: String, detail: String, on: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if icon == "bluetooth" { Image(nsImage: Icons.bluetooth(15, Skin.theme.color(on ? "on_primary" : "on_surface"))) } else { Symbol(name: icon) }
                VStack(alignment: .leading, spacing: 1) { Text(title).fontWeight(.semibold); Text(detail).font(face(11)).opacity(0.75).lineLimit(1) }
                Spacer(minLength: 0)
            }.padding(10).frame(width: 136, height: 50).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(ink(on ? "on_primary" : "on_surface")).background(ink(on ? "primary" : "on_surface/0.08"), in: RoundedRectangle(cornerRadius: 11))
    }
}
struct Slide: View {
    let value: Double; var height: CGFloat = 8; var live = true
    var rest: Double? = nil                         // not live, but also sets once when held still for this many seconds
    var moving: ((Double?) -> Void)? = nil          // the value under the finger, nil when let go
    let set: (Double) -> Void
    @State private var drag: Double?
    @State private var still: DispatchWorkItem?
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(ink("on_surface/0.14")); Capsule().fill(ink("primary")).frame(width: max(height, g.size.width * min(1, max(0, drag ?? value))))
            }.contentShape(Rectangle().inset(by: -8)).gesture(DragGesture(minimumDistance: 0)
                .onChanged { let v = min(1, max(0, $0.location.x / g.size.width)); guard v != drag else { return }; drag = v; moving?(v); if live { set(v) }
                    if let rest { still?.cancel(); let w = DispatchWorkItem { set(v) }; still = w; DispatchQueue.main.asyncAfter(deadline: .now() + rest, execute: w) } }
                .onEnded { still?.cancel(); still = nil; set(min(1, max(0, $0.location.x / g.size.width))); drag = nil; moving?(nil) })
        }.frame(height: height)
    }
}

struct Switch: View {
    let on: Bool, action: () -> Void
    var body: some View {
        Capsule().fill(ink(on ? "primary" : "on_surface/0.18")).frame(width: 36, height: 21).overlay(alignment: on ? .trailing : .leading) { Circle().fill(ink(on ? "on_primary" : "surface")).padding(2.5) }
            .contentShape(Capsule()).onTapGesture(perform: action).animation(.snappy(duration: 0.2), value: on)
    }
}
struct PanelBody: View {
    let kind: String, widget: String
    @ObservedObject var s = Store.shared
    var body: some View {
        switch kind {
        case "calendar": CalendarPanel()
        case "music": MusicPanel(s: s).frame(width: 290)
        case "volume": VStack(alignment: .leading, spacing: 8) { volume; Row { Actions.perform("panel.microphone") } label: { HStack { Symbol(name: "mic.fill", size: 12).frame(width: 20); Text("Microphone…") } }.padding(.horizontal, -10) }.frame(width: 260)
        case "brightness": brightness.frame(width: 260)
        case "microphone": MicPanel().frame(width: 270)
        case "wifi": wifi.frame(width: 260)
        case "bluetooth": bluetooth.frame(width: 270)
        case "battery": battery.frame(width: 240)
        case "script": script.frame(width: 260)
        case "control":
            VStack(spacing: 12) {
                HStack { Text("Control center").font(face(14, .semibold)); Spacer(); Button { Actions.perform("settings.open") } label: { Symbol(name: "gearshape.fill", size: 13).frame(width: 24, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).help("Bar settings") }
                HStack(spacing: 8) {
                    Tile(icon: s.wifi.on ? "wifi" : "wifi.slash", title: "Wi-Fi", detail: s.wifi.on ? s.wifi.name ?? (s.wifi.connected ? "Connected" : "Not connected") : "Off", on: s.wifi.on) { Actions.perform("wifi.toggle") }
                    Tile(icon: "bluetooth", title: "Bluetooth", detail: s.btOn ? s.btDevices.first { $0.connected }?.name ?? "On" : "Off", on: s.btOn) { Actions.perform("bluetooth.toggle") }
                }
                brightness; volume
                if s.music != nil { Divider().overlay(ink("outline_variant")); MusicPanel(s: s) }
            }.frame(width: 280)
        default: Text("There is no panel called “\(kind)”.")
        }
    }
    func head(_ t: String, _ d: String) -> some View { HStack { Text(t).fontWeight(.semibold); Spacer(); Text(d).foregroundStyle(ink("on_surface_variant")).monospacedDigit() } }
    var volume: some View {
        VStack(spacing: 10) {
            head("Volume", s.muted ? "Muted" : "\(Int((s.volume * 100).rounded()))%")
            HStack(spacing: 10) {
                Button { Actions.perform("volume.mute") } label: { Symbol(name: s.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 22) }.buttonStyle(.plain)
                Slide(value: Double(s.volume)) { VolumeSource.shared.set(Float($0)) }
            }
        }
    }
    func title(_ t: String, on: Bool, _ a: String) -> some View { HStack { Text(t).font(face(15, .semibold)); Spacer(); Switch(on: on) { Actions.perform(a) } } }
    func fact(_ t: String, _ d: String) -> some View { HStack { Text(t).foregroundStyle(ink("on_surface_variant")); Spacer(); Text(d).monospacedDigit().lineLimit(1) } }
    var brightness: some View {
        VStack(spacing: 10) {
            head("Brightness", "\(Int((s.brightness * 100).rounded()))%")
            HStack(spacing: 10) { Symbol(name: "sun.max.fill").frame(width: 22); Slide(value: Double(s.brightness)) { BrightnessSource.shared.set(Float($0)) } }
        }
    }
    var wifi: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Wi-Fi", on: s.wifi.on, "wifi.toggle")
            if s.wifi.connected {
                if let n = s.wifi.name { fact("Network", n) } else { Row { WifiSource.shared.askForName() } label: { Text("Show network name…") }.padding(.horizontal, -10) }
                fact("Signal", s.wifi.rssi > -55 ? "Excellent" : s.wifi.rssi > -67 ? "Good" : s.wifi.rssi > -75 ? "Fair" : "Weak"); fact("Speed", "\(Int(s.wifi.rate)) Mbps")
            }
            VStack(spacing: 0) {
                Row { Actions.perform("wifi.settings") } label: { Text("Wi-Fi settings…") }
            }.padding(.horizontal, -10)
        }
    }
    var bluetooth: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Bluetooth", on: s.btOn, "bluetooth.toggle")
            VStack(spacing: 0) {
                ForEach(s.btDevices) { d in
                    Row { BluetoothSource.shared.toggle(device: d.id) } label: {
                        HStack { Circle().fill(ink(d.connected ? "primary" : "on_surface/0.2")).frame(width: 7, height: 7); Text(d.name).lineLimit(1); Spacer()
                            Text(d.battery.map { "\($0)%" } ?? (d.connected ? "Connected" : "")).foregroundStyle(ink("on_surface_variant")) }
                    }
                }
                if s.btDevices.isEmpty { Text(s.btOn ? "No paired devices" : "Turn Bluetooth on to see your devices").foregroundStyle(ink("on_surface_variant")).padding(10) }
                Row { Actions.perform("bluetooth.settings") } label: { Text("Bluetooth settings…") }
            }.padding(.horizontal, -10)
        }
    }
    var battery: some View {
        let b = s.battery ?? Battery()
        return VStack(spacing: 10) {
            head("Battery", "\(b.percent)%")
            Capsule().fill(ink("on_surface/0.14")).frame(height: 8).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(ink("primary")).frame(width: g.size.width * Double(b.percent) / 100) } }
            fact(b.charging && b.percent < 100 ? "Charging" : b.plugged && b.percent >= 100 ? "Fully charged" : b.plugged ? "Plugged in" : "On battery", b.minutes > 0 ? "\(b.minutes / 60)h \(b.minutes % 60)m \(b.charging ? "to full" : "left")" : "")
            Row { Actions.perform("battery.settings") } label: { Text("Battery settings…") }.padding(.horizontal, -10)
        }
    }
    var script: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array((s.scripts[widget]?.panel ?? []).enumerated()), id: \.offset) { _, i in
                let text = i["text"] as? String ?? "", v = i["value"] as? Double ?? 0, a = i["action"] as? String ?? ""
                switch i["type"] as? String {
                case "button": Row { Actions.perform(a, widget: widget) } label: { Text(text) }.padding(.horizontal, -10)
                case "progress": head(text, "\(Int(v * 100))%"); Slide(value: v) { _ in }.allowsHitTesting(false)
                case "slider": head(text, ""); Slide(value: v, live: false) { Actions.perform(a.replacingOccurrences(of: "{value}", with: String(format: "%.2f", $0)), widget: widget, value: $0) }
                case "note": Text(text).font(face(11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                default: HStack(spacing: 9) {
                    if let icon = i["icon"] as? String { Symbol(name: icon, size: 13).frame(width: 20) }
                    Text(text); Spacer(); Text(i["detail"] as? String ?? "").foregroundStyle(ink("on_surface_variant")).monospacedDigit()
                }
                }
            }
        }
    }
}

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

struct CalendarPanel: View {
    @State private var offset = 0
    var body: some View {
        let cal = Calendar.current, first = cal.date(byAdding: .month, value: offset, to: cal.dateInterval(of: .month, for: Date())!.start)!
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = (0..<42).map { cal.date(byAdding: .day, value: $0 - lead, to: first)! }
        let symbols = (0..<7).map { cal.veryShortStandaloneWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(first.formatted(.dateTime.month(.wide).year())).font(face(15, .semibold))
                    Text("Today is " + Date().formatted(.dateTime.weekday(.wide).day().month())).font(face(11)).foregroundStyle(ink("on_surface_variant"))
                }
                Spacer()
                ForEach([("chevron.left", -1), ("circle.fill", 0), ("chevron.right", 1)], id: \.1) { i in
                    Button { offset = i.1 == 0 ? 0 : offset + i.1 } label: { Symbol(name: i.0, size: i.1 == 0 ? 6 : 12).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow { ForEach(Array(symbols.enumerated()), id: \.offset) { Text($1).font(face(11, .medium)).foregroundStyle(ink("on_surface_variant")).frame(height: 20) } }
                ForEach(0..<6, id: \.self) { week in GridRow { ForEach(days[week * 7..<week * 7 + 7], id: \.self) { d in
                    let today = cal.isDateInToday(d), inside = cal.isDate(d, equalTo: first, toGranularity: .month)
                    Text("\(cal.component(.day, from: d))").monospacedDigit().fontWeight(today ? .bold : .regular).frame(width: 32, height: 28)
                        .foregroundStyle(today ? ink("on_primary") : ink("on_surface").opacity(inside ? 1 : 0.3)).background(today ? ink("primary") : .clear, in: RoundedRectangle(cornerRadius: 8))
                } } }
            }
        }
    }
}

/// Another app's own menu, drawn in the bar's theme.
struct TrayMenu: View {
    let name: String, entries: [MenuEntry]
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 0) {
            Text(name).font(face(11, .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.horizontal, 10).padding(.bottom, 4)
            Entries(entries: entries)
        } }.scrollIndicators(.never).frame(width: 250).frame(maxHeight: 620).fixedSize(horizontal: false, vertical: true).padding(-6)
    }
    struct Entries: View {
        let entries: [MenuEntry]; @State private var open: [UUID: [MenuEntry]] = [:]
        var shown: [MenuEntry] { entries.enumerated().filter { n, e in !e.separator || (n > 0 && n < entries.count - 1 && !entries[n - 1].separator) }.map(\.element) }
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { e in
                    if e.separator { Rectangle().fill(ink("outline_variant")).frame(height: 1).padding(.vertical, 5).padding(.horizontal, 10) }
                    else if e.enabled {
                        Row {
                            if e.hasChildren { if open[e.id] != nil { open[e.id] = nil } else { open[e.id] = AX.menu(e.element) } }
                            else { AppDelegate.shared.panels.close(); AX.press(e.element) }
                        } label: { HStack { Text(e.title).lineLimit(1); Spacer(); if e.checked { Symbol(name: "checkmark", size: 11) }; if e.hasChildren { Symbol(name: open[e.id] == nil ? "chevron.right" : "chevron.down", size: 10) } } }
                        if let sub = open[e.id] { AnyView(Entries(entries: sub)).padding(.leading, 14) }
                    } else { Text(e.title).foregroundStyle(ink("on_surface_variant").opacity(0.8)).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 5) }
                }
            }
        }
    }
}
