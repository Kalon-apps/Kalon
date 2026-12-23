import Foundation

/// What happens in the picker, apart from how it looks. Nothing is changed before a person takes a picture.
final class PickerModel: ObservableObject {
    @Published private(set) var choice: WallpaperChoice
    /// Why the chosen one could not be used.
    @Published private(set) var problem: String?
    let folder: URL
    /// The wallpaper was changed, so its colours are on their way.
    private(set) var applied = false
    var moved: () -> Void = {}
    var starred: () -> Void = {}
    var left: () -> Void = {}
    /// Shows these colours in the bar and in the picker itself.
    var preview: (Data) -> Void = { _ in }
    /// How long a picture has to stay in sight for that. Someone flipping through twenty would only see the bar flicker.
    var pause = 0.12
    /// The person stopped at a picture.
    private(set) var settled = false
    private let apply: (URL) throws -> Void, passStar: (String) -> Void
    private var colors: [URL: Data] = [:], shown: URL?, timer: Timer?, closing = false

    init(_ choice: WallpaperChoice, folder: URL, apply: @escaping (URL) throws -> Void, star: @escaping (String) -> Void) {
        (self.choice, self.folder, self.apply, passStar) = (choice, folder, apply, star)
        settle()
    }

    func obey(_ order: PickerOrder) {
        guard !closing else { return }
        switch order {
        case .step(let by): go(to: choice.index + by)
        case .go(let place): go(to: place)
        case .first: go(to: 0)
        case .last: go(to: choice.pictures.count - 1)
        case .star:
            guard let name = choice.chosen?.lastPathComponent else { return }
            choice.star()
            passStar(name)
            starred()
        case .use: use()
        case .leave: leave()
        }
    }
    private func go(to place: Int) {
        let before = choice.index
        choice.go(to: place)
        guard choice.index != before else { return }
        problem = nil
        settle()
        moved()
    }
    private func use() {
        guard let picture = choice.chosen else { return }
        if !choice.isNow {
            do { try apply(picture) } catch {
                problem = error.localizedDescription
                return
            }
            applied = true
        }
        show()
        leave()
    }
    private func leave() {
        closing = true
        timer?.invalidate()
        left()
    }

    // MARK: its colours
    /// They are worked out in the background and may come before or after the picture is in sight.
    func found(colors data: Data, of picture: URL) {
        colors[picture] = data
        if settled { show() }
    }
    private func settle() {
        settled = false
        timer?.invalidate()
        timer = .scheduledTimer(withTimeInterval: pause, repeats: false) { [weak self] _ in
            self?.settled = true
            self?.show()
        }
    }
    private func show() {
        guard !closing, let picture = choice.chosen, picture != shown, let data = colors[picture] else { return }
        shown = picture
        preview(data)
    }
}
