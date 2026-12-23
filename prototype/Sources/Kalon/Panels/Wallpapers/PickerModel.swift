import Foundation

/// What the model asks of the screen, which knows where things are.
protocol PickerScreen: AnyObject {
    /// Another one was chosen.
    func moved()
    func starred()
    /// The tiles are laid out in another way.
    func turned()
    /// The chosen one fills the screen, or no longer does.
    func previewed()
    func next(_ way: Way) -> Int?
    /// Shows the chosen one on the whole screen for good, and then calls `finish` or `failed`.
    func take()
    func leave()
}

/// What happens in the picker, apart from how it looks. Nothing is changed before a person takes a picture.
final class PickerModel: ObservableObject {
    enum Mode { case tiles, preview, taking, gone }
    @Published private(set) var choice: WallpaperChoice
    @Published private(set) var mode = Mode.tiles
    /// The name of the way the tiles are laid out.
    @Published private(set) var look: String
    /// Why the chosen one could not be used.
    @Published private(set) var problem: String?
    let folder: URL
    /// The wallpaper was changed, so its colours are on their way.
    private(set) var applied = false
    weak var screen: PickerScreen?

    /// What changes something outside of the picker.
    struct Hands {
        var apply: (URL) throws -> Void, star: (String) -> Void, look: (String) -> Void, settings: () -> Void
    }
    private let hands: Hands
    init(_ choice: WallpaperChoice, look: String, folder: URL, _ hands: Hands) {
        (self.choice, self.look, self.folder, self.hands) = (choice, PickerLooks.find(look).name, folder, hands)
    }

    func obey(_ order: PickerOrder) {
        switch (mode, order) {
        case (.taking, _), (.gone, _): break
        case (_, .settings): hands.settings()
        case (.preview, .back), (.preview, .look): show(.tiles)
        case (.preview, .move(let way)): if way == .left || way == .right { go(to: choice.index + (way == .right ? 1 : -1)) }
        case (.preview, .turn): break
        case (_, .back): leave()
        case (_, .look): if choice.chosen != nil { show(.preview) }
        case (_, .turn): turn()
        case (_, .move(let way)): if let next = screen?.next(way) { go(to: next) }
        case (_, .go(let place)): go(to: place)
        case (_, .first): go(to: 0)
        case (_, .last): go(to: choice.pictures.count - 1)
        case (_, .star): star()
        case (_, .use):
            guard choice.chosen != nil else { return }
            (mode, problem) = (.taking, nil)
            screen?.take()
        }
    }
    private func go(to place: Int) {
        let before = choice.index
        choice.go(to: place)
        guard choice.index != before else { return }
        problem = nil
        screen?.moved()
    }
    private func show(_ mode: Mode) {
        (self.mode, problem) = (mode, nil)
        screen?.previewed()
    }
    private func turn() {
        look = PickerLooks.after(look).name
        hands.look(look)
        screen?.turned()
    }
    private func star() {
        guard let name = choice.chosen?.lastPathComponent else { return }
        choice.star()
        hands.star(name)
        screen?.starred()
    }

    // MARK: taking it
    /// The picture is on the whole screen, so nobody sees the real one change behind it.
    func finish() {
        guard mode == .taking, let picture = choice.chosen else { return }
        if !choice.isNow {
            do { try hands.apply(picture) } catch { return failed(error.localizedDescription) }
            applied = true
        }
        leave()
    }
    func failed(_ why: String) {
        guard mode == .taking || mode == .preview else { return }
        show(.tiles)
        problem = why
    }
    private func leave() {
        mode = .gone
        screen?.leave()
    }
    /// Something else closes it. What was taken counts, though its circle is still growing.
    func end() {
        if mode == .taking, let picture = choice.chosen, !choice.isNow { applied = (try? hands.apply(picture)) != nil }
        mode = .gone
    }
}
