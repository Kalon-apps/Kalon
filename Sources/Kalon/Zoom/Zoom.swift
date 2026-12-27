import AppKit

/// Makes the whole screen larger around the pointer, in steps.
/// Before the first step there is nothing, and back at normal size there is nothing again: no listener, no clock, no engine.
/// To be stuck in a large screen is the worst that can happen, so every step is read back from macOS and asked for again if it did not
/// arrive, and what cannot be taken back now is taken back at the next start.
final class Zoom {
    enum Order: String { case `in`, out, reset, toggle }

    private let open: () -> ZoomEngine?, senses: ZoomSenses, left: ZoomLeftover
    /// Says something to the person.
    var told: (_ title: String, _ words: String) -> Void = { Notifications.shared.deliver(Note(app: "Kalon", title: $0, body: $1)) }
    private var said: Set<String> = []

    private var settings: ZoomSettings?, engine: ZoomEngine?, view: ZoomView?
    /// Where it is going, or has arrived. 1 is normal.
    private var goal: CGFloat = 1
    private var arrived = false, push = CGSize.zero
    private var glide: (from: CGFloat, since: Double)?
    /// Counts the wishes, so that a new one makes void what an older one still had planned.
    private var wish = 0

    init(open: @escaping () -> ZoomEngine? = SkyLightZoom.ifAllowed, senses: ZoomSenses = MacSenses(), left: ZoomLeftover = .kept) {
        (self.open, self.senses, self.left) = (open, senses, left)
    }

    /// When the bar has read its settings. The first time it also takes back what an earlier Kalon left behind.
    func use(_ config: Config, restart: Bool) {
        let new = ZoomSettings(config)
        let isNew = settings != new
        if settings == nil, isLeftOver() { go(to: 1, atOnce: true) }
        settings = new
        if let view, restart || isNew || view.screen != senses.screen { go(to: 1, atOnce: true) }
    }
    func obey(_ order: Order) {
        guard let steps = settings?.steps, let first = steps.first else { return }
        switch order {
        case .in: if let next = steps.first(where: { $0 > goal + Self.near }) { go(to: next) }
        case .out: if goal > 1 { go(to: steps.last { $0 < goal - Self.near } ?? 1) }
        case .reset: go(to: 1)
        case .toggle: go(to: goal > 1 ? 1 : first)
        }
    }
    /// Back to normal before the program ends. Nothing can be repeated later, so it waits here, but not for long.
    func stop() {
        guard view != nil || isLeftOver(), begin(1), let engine, let view else { return }
        let normal = ZoomView(screen: view.screen)
        for pause in [0] + Self.pauses {
            if pause > 0 { senses.sleep(pause) }
            if engine.show(normal, sharp: false), isThere(1) {
                left.clear()
                break
            }
        }
        rest()
    }

    /// Whether the screen is still large from an earlier time, by Kalon and not by the person.
    private func isLeftOver() -> Bool {
        guard left.isSet, let now = open()?.factor else { return false }
        if left.fits(now) { return true }
        left.clear()
        return false
    }

    // MARK: one step
    /// How long to wait before each further try.
    private static let pauses = [0.05, 0.1, 0.2, 0.4, 0.8]
    /// Two sizes this close are the same.
    private static let near: CGFloat = 0.005

    private func go(to new: CGFloat, atOnce: Bool = false) {
        guard begin(new), var view else { return }
        wish += 1
        goal = new
        (arrived, push) = (false, .zero)
        left.note(view.factor, new)
        let seconds = settings?.seconds ?? 0
        if seconds > 0, !atOnce, !senses.still {
            glide = (view.factor, senses.now)
            senses.nextFrame { [weak self] in self?.frame() }
        } else {
            glide = nil
            turn(&view, to: new)
            ask()
        }
    }
    /// Gets hold of macOS when nothing is under way. `false` when there is nothing to do, or nothing that may be done.
    private func begin(_ new: CGFloat) -> Bool {
        if view != nil { return true }
        guard let engine = open(), let now = engine.factor else {
            if new > 1 { say("Zoom does not work here", "This version of macOS does not let Kalon make the screen larger. Everything else goes on as before.") }
            return false
        }
        let isNormal = now < 1 + Self.near
        if isNormal, new == 1 {
            left.clear()
            return false
        }
        if !isNormal, new > 1, !left.fits(now) {
            say("The zoom of macOS is on", "Go back to normal size there first. Then Kalon can zoom.")
            return false
        }
        self.engine = engine
        view = ZoomView(screen: senses.screen, factor: now)
        senses.start(
            moved: { [weak self] in self?.moved($0) }, away: { [weak self] in self?.go(to: 1, atOnce: true) })
        return true
    }
    private func turn(_ view: inout ZoomView, to factor: CGFloat) {
        let hand = view.hand(over: senses.pointer)
        view.zoom(to: factor, hand: hand)
        if settings?.follow == .pointer { view.follow(.pointer, hand: hand, push: .zero) }
        self.view = view
    }
    /// Asks for the view at the end of a step, reads whether macOS shows it, and asks again if it does not.
    private func ask(_ round: Int = 0) {
        guard let engine, let view else { return }
        if engine.show(view, sharp: settings?.sharp ?? false), isThere(goal) { return arrive() }
        guard round < Self.pauses.count else { return fail() }
        let mine = wish
        senses.after(Self.pauses[round]) { [weak self] in if self?.wish == mine { self?.ask(round + 1) } }
    }
    private func isThere(_ factor: CGFloat) -> Bool { engine?.factor.map { abs($0 - factor) < Self.near } ?? false }
    private func arrive() {
        if goal == 1 {
            left.clear()
            rest()
        } else {
            left.note(goal, goal)
            arrived = true
            moved(.zero)  // the pointer may be somewhere else by now
        }
    }
    private func fail() {
        if goal > 1 {
            say("Zoom did not work", "macOS did not make the screen larger. The screen goes back to normal.")
            go(to: 1, atOnce: true)
        } else {
            if isThere(1) { left.clear() } else if left.isSet {
                say("The screen may still be large", "Use “Zoom back to normal” once more, or start Kalon again.")
            }
            rest()
        }
    }
    private func rest() {
        senses.stop()
        wish += 1
        (engine, view, glide) = (nil, nil, nil)
        (goal, arrived, push) = (1, false, .zero)
    }

    // MARK: movement
    private func moved(_ by: CGSize) {
        guard arrived, settings?.follow != .still else { return }
        push.width += by.width
        push.height += by.height
        senses.nextFrame { [weak self] in self?.frame() }
    }
    /// One picture of an animation, or one step after the pointer.
    private func frame() {
        guard var view, let engine else { return }
        if let glide {
            let part = min(1, (senses.now - glide.since) / max(0.001, settings?.seconds ?? 0))
            turn(&view, to: part < 1 ? glide.from + (goal - glide.from) * (1 - pow(1 - part, 3)) : goal)  // quick at first, then calm
            if part < 1 {
                _ = engine.show(view, sharp: settings?.sharp ?? false)
                senses.nextFrame { [weak self] in self?.frame() }
            } else {
                self.glide = nil
                ask()
            }
        } else if arrived, let follow = settings?.follow {
            view.follow(follow, hand: view.hand(over: senses.pointer), push: push)
            push = .zero
            guard view != self.view else { return }
            let isMoved = view.request != self.view?.request
            self.view = view
            if isMoved { _ = engine.show(view, sharp: settings?.sharp ?? false) }
        }
    }

    /// Each thing once, because the next press would only say it again.
    private func say(_ title: String, _ words: String) { if said.insert(title).inserted { told(title, words) } }
}
