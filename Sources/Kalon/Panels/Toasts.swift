import SwiftUI

/// Notifications on their way past: a stack of cards at the edge of the screen.
final class Toasts: ObservableObject {
    static let shared = Toasts()
    @Published fileprivate private(set) var notes: [Note] = []
    fileprivate var act: (NoteAct, String) -> Void = { _, _ in }, hovered = false
    private var window: NSPanel?, place = PanelOrder.Place(screen: .zero, bars: []), ends: [String: Date] = [:], clock: Timer?
    /// Tells when the last one has left.
    var empty: () -> Void = {}
    var isEmpty: Bool { notes.isEmpty }

    func show(_ note: Note, at place: PanelOrder.Place, act: @escaping (NoteAct, String) -> Void) {
        self.place = place
        self.act = act
        Motion.use(Skin.config)
        ends[note.id] = Date().addingTimeInterval(Skin.config.num("notifications", "seconds"))
        if window == nil { open() }
        // A spring of the chosen style, or the usual curve.
        let spring = PanelStyle.current.map { Animation.spring(response: $0.across * Motion.pace, dampingFraction: $0.damping) }
        withAnimation(spring ?? Animation(.quickPlace)) { notes = Array(([note] + notes).prefix(5)) }
        if clock == nil { clock = .scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() } }
    }
    fileprivate func leave(_ id: String) {
        withAnimation(Animation(.leave)) { notes.removeAll { $0.id == id } }
        ends[id] = nil
        if notes.isEmpty {
            clock?.invalidate()
            clock = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                if notes.isEmpty {
                    window?.orderOut(nil)
                    window = nil
                    empty()
                }
            }
        }
    }
    /// They wait while the pointer is on them.
    private func tick() {
        if hovered { ends = ends.mapValues { max($0, Date().addingTimeInterval(2)) } }
        for note in notes where ends[note.id] ?? .distantPast < Date() { leave(note.id) }
    }

    private func open() {
        let new = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        new.title = "Kalon notifications"
        new.isOpaque = false
        new.backgroundColor = .clear
        new.hasShadow = false
        new.hidesOnDeactivate = false
        new.level = .popUpMenu
        new.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        let host = Host(rootView: AnyView(Stack(model: self).onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.fit($0) }))
        host.sizingOptions = []
        new.contentView = host
        Rehearsal.hide(new)
        window = new
        fit(host.fittingSize)
        new.orderFrontRegardless()
    }
    private final class Host: NSHostingView<AnyView> { override func acceptsFirstMouse(for: NSEvent?) -> Bool { true } }
    private func fit(_ size: CGSize) {
        guard let window, let screen = NSScreen.screens.first(where: { $0.frame == place.screen }) ?? NSScreen.main else { return }
        let spot = Skin.config.str("notifications", "position")
        let free = Standing.free(screen.frame, notch: spot == "top" ? screen.safeAreaInsets.top : 0, place.bars)
        let away = Skin.config.num("panel", "distance")
        let x = spot.hasSuffix("left") ? free.minX + 4 : spot.hasSuffix("right") ? free.maxX - size.width - 4 : screen.frame.midX - size.width / 2
        let y = spot.hasPrefix("bottom") ? free.minY + away - 6 : free.maxY - away - size.height + 6
        window.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    private struct Stack: View {
        @ObservedObject var model: Toasts
        var body: some View {
            let config = Skin.config!
            let spot = config.str("notifications", "position")
            let low = spot.hasPrefix("bottom")
            let edge: Edge = spot.hasSuffix("left") ? .leading : spot.hasSuffix("right") ? .trailing : low ? .bottom : .top
            VStack(spacing: 8) {
                ForEach(low ? model.notes.reversed() : model.notes) { note in
                    Card(note: note, model: model).transition(PanelStyle.current?.fades == true ? .opacity : .move(edge: edge).combined(with: .opacity))
                }
            }
            .padding(10).fixedSize().onHover { model.hovered = $0 }
        }
    }
    private struct Card: View {
        let note: Note
        @ObservedObject var model: Toasts
        @State private var over = false
        @State private var pulled = CGFloat(0)
        var body: some View {
            let config = Skin.config!
            let shape = RoundedRectangle(cornerRadius: config.num("panel", "radius"))
            NoteRow(note: note, lines: 4) {
                model.act($0, note.id)
                model.leave(note.id)
            }
            .padding(13).frame(width: config.num("notifications", "width")).font(face(13)).foregroundStyle(ink("on_surface"))
            .background(ink(config.str("panel", "background")).opacity(config.num("panel", "background_opacity")), in: shape)
            .overlay(shape.strokeBorder(ink(config.str("panel", "border")), lineWidth: config.num("panel", "border_width")))
            .overlay(alignment: .topLeading) {
                if over {
                    IconButton("xmark", "Close", size: 9) { model.leave(note.id) }.scaleEffect(0.7).background(ink("surface"), in: Circle().inset(by: 5))
                        .offset(x: -9, y: -9)
                }
            }
            .shadow(color: .black.opacity(config.flag("panel", "shadow") ? 0.22 : 0), radius: 7, y: 2)
            .offset(x: pulled).opacity(1 - Double(abs(pulled)) / 260).onHover { over = $0 }
            .gesture(
                DragGesture(minimumDistance: 12).onChanged { pulled = $0.translation.width }.onEnded {
                    if abs($0.translation.width) > 90 { model.leave(note.id) } else { withAnimation(.snappy) { pulled = 0 } }
                })
        }
    }
}

/// One notification, in a card of its own or in the control center's list.
struct NoteRow: View {
    let note: Note, lines: Int, act: (NoteAct) -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Group {
                if let path = note.path ?? OwnPicture.path(of: note.app) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
                } else {
                    Symbol(name: "bell.fill", size: 15).frame(maxWidth: .infinity, maxHeight: .infinity).background(
                        ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8))
                }
            }.frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(note.app).font(face(11, .medium)).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
                    Spacer()
                    Text(note.at.timeIntervalSinceNow > -60 ? "now" : note.at.formatted(.dateTime.hour().minute())).font(face(11)).foregroundStyle(
                        ink("on_surface_variant"))
                }
                if !note.title.isEmpty { Text(note.title).fontWeight(.semibold).lineLimit(2) }
                if !note.body.isEmpty { Text(note.body).lineLimit(lines).foregroundStyle(ink("on_surface").opacity(0.85)) }
                if !note.buttons.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(note.buttons, id: \.self) { name in
                            Button {
                                act(.press(name))
                            } label: {
                                Text(name).font(face(12, .medium)).padding(.horizontal, 11).frame(height: 26).background(ink("on_surface/0.09"), in: Capsule())
                                    .contentShape(Capsule())
                            }.buttonStyle(.plain)
                        }
                    }.padding(.top, 5)
                }
            }
        }.contentShape(Rectangle()).onTapGesture { act(.open) }.accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}
