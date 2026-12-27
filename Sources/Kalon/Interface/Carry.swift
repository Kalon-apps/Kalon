import SwiftUI

/// Something being moved with the pointer. What is under it decides where it would land, and the rest makes room at once.
///
/// macOS has dragging of its own, but that one starts late, shows nothing of where a thing will land, and flies back when it is let go
/// between two others. This one stays inside its area, which holds the gesture, so what is moved may be drawn anew somewhere else meanwhile.
final class Carry: ObservableObject {
    static let space = "carry"
    @Published fileprivate(set) var item: String?
    /// Where everything stands, as it was last drawn.
    fileprivate(set) var frames: [String: CGRect] = [:]
    /// While something changes places it is there twice for a moment: where it was, fading out, and where it is now. The newest comes last.
    private var copies: [String: [(copy: Copy, box: CGRect)]] = [:]
    fileprivate final class Copy {}
    fileprivate let hand = Hand()

    /// Apart from the rest, because this changes with every step of the pointer and only the thing in the hand cares.
    fileprivate final class Hand: ObservableObject {
        @Published var corner = CGPoint.zero
        var grip = CGPoint.zero, size = CGSize.zero, landing = false
    }

    fileprivate func pick(_ item: String, at spot: CGPoint) {
        guard let box = frames[item] else { return }
        hand.grip = CGPoint(x: spot.x - box.minX, y: spot.y - box.minY)
        hand.size = box.size
        hand.corner = box.origin
        self.item = item
    }
    /// It glides into its place, or into what took it. Only then the real one shows there.
    fileprivate func land(in goal: String?) {
        guard let item = goal ?? item, !hand.landing else { return }
        hand.landing = true
        withAnimation(.snappy(duration: Motion.still ? 0 : 0.2)) {
            hand.corner = frames[item]?.origin ?? hand.corner
        } completion: { [self] in
            hand.landing = false
            self.item = nil
        }
    }
    fileprivate func stands(_ item: String, _ box: CGRect, _ copy: Copy) {
        copies[item] = (copies[item] ?? []).filter { $0.copy !== copy } + [(copy, box)]
        settle(item)
    }
    /// One that was fading out and is needed again says nothing, because it never moved. So its place counts again when the other one goes.
    fileprivate func leaves(_ item: String, _ copy: Copy) {
        copies[item]?.removeAll { $0.copy === copy }
        settle(item)
    }
    private func settle(_ item: String) {
        guard let box = copies[item]?.last?.box else {
            (copies[item], frames[item]) = (nil, nil)
            return
        }
        frames[item] = box
        // Its place moved while it was on its way there.
        if hand.landing, item == self.item, hand.corner != box.origin { withAnimation(.snappy(duration: 0.15)) { hand.corner = box.origin } }
    }
}

extension View {
    /// Says where this stands, so that it can be picked up or have something put beside it.
    func stands(_ name: String, in carry: Carry) -> some View {
        modifier(StandsHere(name: name, carry: carry))
    }
    /// The place it will take while it is in the hand: an empty outline.
    func slot(_ name: String, in carry: Carry, radius: CGFloat) -> some View {
        let away = carry.item == name
        return opacity(away ? 0 : 1).overlay {
            if away {
                RoundedRectangle(cornerRadius: radius).fill(ink("primary/0.1")).strokeBorder(
                    ink("primary/0.6"), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }.stands(name, in: carry)
    }
}

private struct StandsHere: ViewModifier {
    let name: String, carry: Carry
    @State private var copy = Carry.Copy()
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Carry.space)) }) { carry.stands(name, $0, copy) }
            .onDisappear { carry.leaves(name, copy) }
    }
}

/// The area things are moved in. `names` are those that can be picked up, what lies on top first.
struct CarryArea<Content: View, Held: View>: View {
    @ObservedObject var carry: Carry
    let names: () -> [String]
    /// Over here now. Called again and again.
    let over: (String, CGPoint) -> Void
    /// Says what took it, when that is not a place in this area.
    let drop: () -> String?
    @ViewBuilder let held: (String) -> Held
    @ViewBuilder let content: Content
    @GestureState private var down = false

    var body: some View {
        content.coordinateSpace(.named(Carry.space)).overlay(alignment: .topLeading) {
            if let item = carry.item { InHand(hand: carry.hand) { held(item) } }
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named(Carry.space)).updating($down) { _, down, _ in down = true }.onChanged { drag in
                if carry.item == nil, let name = names().first(where: { carry.frames[$0]?.contains(drag.startLocation) == true }) {
                    carry.pick(name, at: drag.startLocation)
                }
                guard let item = carry.item, !carry.hand.landing else { return }
                carry.hand.corner = CGPoint(x: drag.location.x - carry.hand.grip.x, y: drag.location.y - carry.hand.grip.y)
                over(item, drag.location)
                follow()
            }.onEnded { _ in finish() }
        )
        .onChange(of: down) { if !down { finish() } }  // also when something interrupts it
    }
    private func finish() {
        guard carry.item != nil, !carry.hand.landing else { return }
        carry.land(in: drop())
    }
    /// The page scrolls along when the pointer leaves it at the top or the bottom.
    private func follow() {
        guard let event = NSApp.currentEvent, let page = event.window?.contentView?.hitTest(event.locationInWindow)?.enclosingScrollView?.documentView else {
            return
        }
        page.autoscroll(with: event)
    }
}
/// A list whose things change places by being dragged. The order is only told when one is let go.
struct Arranging<Held: View, Content: View>: View {
    let list: [String], put: ([String]) -> Void
    @ViewBuilder let held: (String) -> Held
    /// The list as it stands now, with each thing in its `slot`.
    @ViewBuilder let content: ([String], Carry) -> Content
    @StateObject private var carry = Carry()
    @State private var order: [String]?
    var body: some View {
        let shown = order ?? list
        CarryArea(carry: carry) {
            shown
        } over: { item, spot in
            let new = Carry.moved(item, to: spot, in: shown, carry.frames)
            if new != shown { withAnimation(.snappy(duration: Motion.still ? 0 : 0.22)) { order = new } }
        } drop: {
            if let order, order != list { put(order) }
            return nil
        } held: {
            held($0)
        } content: {
            content(shown, carry)
        }
        .onChange(of: carry.item) { if carry.item == nil { order = nil } }
    }
}
extension Carry {
    /// The list with one thing where the pointer is: in front of the first one whose middle comes after it, reading line by line.
    static func moved(_ item: String, to spot: CGPoint, in list: [String], _ frames: [String: CGRect]) -> [String] {
        var new = list.filter { $0 != item }
        let next = new.firstIndex { name in
            guard let box = frames[name] else { return false }
            return spot.y < box.minY || (spot.y <= box.maxY && spot.x < box.midX)
        }
        new.insert(item, at: next ?? new.count)
        return new
    }
}
private struct InHand<Content: View>: View {
    @ObservedObject var hand: Carry.Hand
    @ViewBuilder let content: Content
    var body: some View {
        content.frame(width: hand.size.width, height: hand.size.height, alignment: .topLeading).compositingGroup().shadow(
            color: .black.opacity(0.22), radius: 9, y: 4
        )
        .offset(x: hand.corner.x, y: hand.corner.y).allowsHitTesting(false).accessibilityHidden(true)
    }
}
