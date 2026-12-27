import AppKit

/// How the icons of other apps are painted.
enum IconColors: String {
    /// Everything in the colour of the bar's text.
    case one = "one color"
    /// The same, but a small coloured part keeps its colour, such as the green dot of "available" or a red one for news.
    case status
    /// As the menu bar of macOS shows it: what has a colour keeps it, and only black, white and grey follow the bar.
    case macOS

    init(_ config: Config) { self = (config.own("tray", "icon_colors") as? String).flatMap(IconColors.init) ?? .one }

    /// The older setting knew only two of them. It counts as long as the file says nothing in the new words.
    static func understood(_ root: Table, _ user: Table) -> Table {
        guard let old = user.get(["widget", "tray", "monochrome"]) as? Bool, user.get(["widget", "tray", "icon_colors"]) == nil else { return root }
        var root = root
        root.set(["widget", "tray", "icon_colors"], (old ? IconColors.one : .macOS).rawValue)
        return root
    }

    /// `fresh` is false when nobody knows whether a status in it is still true. Then that part is left out: a wrong one is worse than none.
    func paint(_ picture: NSImage, ink: NSColor, fresh: Bool) -> NSImage {
        guard let image = picture.cgImage(forProposedRect: nil, context: nil, hints: nil), let parts = IconParts(image),
            let done = parts.painted(self, ink: ink, fresh: fresh)
        else { return Icons.tinted(Icons.shape(picture), ink) }
        return NSImage(cgImage: done, size: picture.size)
    }
}

/// An icon taken apart: what is black, white or grey, and each part that has a colour, with whatever is drawn inside it.
struct IconParts {
    private struct Part { var pixels: [Int], isStatus = false }
    private let picture: CGImage, width: Int
    /// The largest thing in the icon is what it is a picture of. `nil` when that is the part without colour.
    private var parts: [Part] = [], body: Int?
    var hasStatus: Bool { parts.contains(where: \.isStatus) }

    init?(_ picture: CGImage) {
        guard let pixels = Pixels(picture) else { return nil }
        self.picture = picture
        (width, parts) = (pixels.width, [])
        guard !pixels.isColourless else { return }
        let height = pixels.height
        let count = width * height
        let solid = (0..<count).map { pixels.alpha($0) > 24 }
        var colored = (0..<count).map { solid[$0] && pixels.isColored($0) }
        // A white check mark on a green disc belongs to the disc. What has air around it does not, even inside a coloured ring.
        for hole in Self.groups(colored.map(!), width) where !hole.contains(where: { Self.isEdge($0, width, height) || !solid[$0] }) {
            for at in hole { colored[at] = true }
        }
        let all = solid.count { $0 }
        let groups = Self.groups(colored, width).filter { $0.count * 100 >= all }  // less is only the edge of something
        let rest = all - groups.map(\.count).reduce(0, +)
        parts = groups.map { Part(pixels: $0) }
        body = parts.indices.max { parts[$0].pixels.count < parts[$1].pixels.count }.flatMap { parts[$0].pixels.count > rest ? $0 : nil }
        let bodySize = body.map { parts[$0].pixels.count } ?? rest
        let box = Self.box((0..<count).filter { solid[$0] }, width)
        for index in parts.indices where index != body && parts[index].pixels.count * 2 < bodySize {
            let own = Self.box(parts[index].pixels, width)
            // Programs put a status into a corner.
            let (x, y) = ((own.midX - box.minX) / box.width, (own.midY - box.minY) / box.height)
            parts[index].isStatus = abs(x - 0.5) > 0.14 && abs(y - 0.5) > 0.14
        }
    }

    func painted(_ colors: IconColors, ink: NSColor, fresh: Bool) -> CGImage? {
        guard let rest = Pixels(picture), let whole = Pixels(picture), let ink = ink.usingColorSpace(.sRGB) else { return nil }
        var kept: [Int] = []
        for (index, part) in parts.enumerated() {
            let old = part.isStatus && !fresh
            let keeps = colors == .macOS || colors == .status && index != body
            guard old || keeps else { continue }
            rest.clear(part.pixels, andFaintBeside: true)
            if !old { kept += part.pixels }
        }
        guard let shape = rest.shape(), let result = Pixels(shape) else { return nil }
        result.tint(red: ink.redComponent, green: ink.greenComponent, blue: ink.blueComponent, alpha: ink.alphaComponent)
        result.put(kept, from: whole)
        return result.image
    }

    /// Everything that hangs together.
    private static func groups(_ wanted: [Bool], _ width: Int) -> [[Int]] {
        var left = wanted
        var groups: [[Int]] = []
        for start in left.indices where left[start] {
            var group = [start]
            var next = 0
            left[start] = false
            while next < group.count {
                let at = group[next]
                next += 1
                for beside in [at % width > 0 ? at - 1 : -1, at % width < width - 1 ? at + 1 : -1, at - width, at + width]
                where left.indices.contains(beside) && left[beside] {
                    left[beside] = false
                    group.append(beside)
                }
            }
            groups.append(group)
        }
        return groups
    }
    private static func isEdge(_ at: Int, _ width: Int, _ height: Int) -> Bool {
        at % width == 0 || at % width == width - 1 || at < width || at >= width * (height - 1)
    }
    private static func box(_ pixels: [Int], _ width: Int) -> CGRect {
        pixels.reduce(CGRect.null) { $0.union(CGRect(x: $1 % width, y: $1 / width, width: 1, height: 1)) }
    }
}
