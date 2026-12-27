import AppKit

/// What a pop-up says: a symbol with a level, or a symbol with a few words.
struct PopUpContent: Equatable {
    var icon: String, words = ""
    var level: Double?
    var off = false
}

/// Decides when something deserves a pop-up. Hears about changes from the sources, like the widgets do.
final class PopUps {
    static let shared = PopUps()
    private var kinds: [PopUpKind] = [], last: [String: PopUpContent] = [:], window: PopUpWindow?, keys: MediaKeys?, config: Config?, theme: Theme?
    private(set) var needs: [Source] = []

    func use(_ config: Config, _ theme: Theme) {
        self.config = config
        self.theme = theme
        window?.close()
        window = nil
        kinds = (config.root.get(["popups", "show"]) as? [Any] ?? []).compactMap { $0 as? String }.compactMap(PopUpKind.find)
        needs = kinds.map(\.source)
        last = [:]
        let takes = kinds.contains { ["volume", "brightness"].contains($0.name) }
        if !takes { keys = nil } else if keys == nil { keys = MediaKeys { [weak self] in self?.press($0, fine: $1) ?? false } }
    }
    /// Called once the sources run, so that what is so already is no news.
    func settle() { for kind in kinds { last[kind.name] = kind.content() } }
    func heard(_ source: Source) {
        for kind in kinds where kind.source === source {
            let new = kind.content()
            let old = last[kind.name]
            last[kind.name] = new
            if let new, new != old, old != nil || kind.fromNothing, !BarApp.shared.panels.isOpen { show(new) }
        }
    }
    func show(_ content: PopUpContent) {
        guard let config, let theme else { return }
        if window == nil { window = PopUpWindow(config, theme) { [weak self] in self?.window = nil } }
        window?.show(content, bars: BarApp.shared.standing)
    }
    private func press(_ key: MediaKeys.Key, fine: Bool) -> Bool {
        let names = kinds.map(\.name)
        let step: Float = fine ? 1 / 64 : 1 / 16
        let sound = SoundSource.output
        let screen = BrightnessSource.shared
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard names.contains("volume"), sound.level != nil else { return false }
            if key == .mute { sound.toggleMute() } else { sound.nudge(key == .volumeUp ? step : -step) }
            DispatchQueue.main.async { PopUpKind.find("volume")?.content().map { self.show($0) } }  // also at the very end of the scale, where nothing changes
        case .brightnessUp, .brightnessDown:
            guard names.contains("brightness"), screen.level != nil else { return false }
            screen.nudge(key == .brightnessUp ? step : -step)
            DispatchQueue.main.async { PopUpKind.find("brightness")?.content().map { self.show($0) } }
        }
        return true
    }
}

/// One reason for a pop-up. To add one: a line here, and its name in the list of `popups` in Resources/settings.toml.
struct PopUpKind {
    let name: String, title: String, icon: String, source: Source
    /// Whether appearing out of nothing counts as a change, such as the first song.
    var fromNothing = false
    let content: () -> PopUpContent?
    static func find(_ name: String) -> PopUpKind? { all.first { $0.name == name } }
    static let all = [
        PopUpKind(name: "volume", title: "Volume", icon: "speaker.wave.2", source: SoundSource.output) {
            let now = SoundSource.output
            return now.level.map {
                PopUpContent(
                    icon: now.muted || $0 == 0
                        ? "speaker.slash.fill" : $0 < 0.34 ? "speaker.wave.1.fill" : $0 < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill",
                    level: Double($0), off: now.muted)
            }
        },
        PopUpKind(name: "brightness", title: "Brightness", icon: "sun.max", source: BrightnessSource.shared) {
            BrightnessSource.shared.level.map { PopUpContent(icon: "sun.max.fill", level: Double($0)) }
        },
        PopUpKind(name: "microphone", title: "Microphone muted", icon: "mic.slash", source: SoundSource.input) {
            SoundSource.input.muted ? PopUpContent(icon: "mic.slash.fill", words: "Microphone off") : PopUpContent(icon: "mic.fill", words: "Microphone on")
        },
        PopUpKind(name: "device", title: "New speaker or headphones", icon: "headphones", source: SoundSource.output) {
            let now = SoundSource.output
            return now.devices.first { $0.id == now.current }.map { PopUpContent(icon: "headphones", words: $0.name) }
        },
        PopUpKind(name: "battery", title: "Battery low", icon: "battery.25percent", source: BatterySource.shared, fromNothing: true) {
            guard let now = BatterySource.shared.battery, !now.plugged, let mark = [5, 10, 20].first(where: { now.percent <= $0 }) else { return nil }
            return PopUpContent(icon: "battery.25percent", words: "Less than \(mark)% left")
        },
        PopUpKind(name: "music", title: "Next song", icon: "music.note", source: MusicSource.shared, fromNothing: true) {
            MusicSource.shared.song.flatMap {
                $0.playing ? PopUpContent(icon: "music.note", words: [$0.title, $0.artist].filter { !$0.isEmpty }.joined(separator: "  ·  ")) : nil
            }
        },
        PopUpKind(name: "awake", title: "Keep awake", icon: "cup.and.saucer", source: AwakeSource.shared) {
            AwakeSource.shared.on
                ? PopUpContent(icon: "cup.and.saucer.fill", words: "Staying awake") : PopUpContent(icon: "moon.zzz.fill", words: "May fall asleep")
        },
        bluetooth,
    ]
    private static var bluetooth: PopUpKind {
        var news = BluetoothNews()
        return PopUpKind(name: "bluetooth", title: "Bluetooth", icon: "bluetooth", source: BluetoothSource.shared) {
            PopUpContent(icon: "bluetooth", words: news.words(on: BluetoothSource.shared.on, devices: BluetoothSource.shared.devices))
        }
    }
}

/// Which device came or went, in words. When none did, the words stay as they were, so no sign is shown.
struct BluetoothNews {
    private var before: [BluetoothDevice]?, wasOn = false, said = "Bluetooth on"
    mutating func words(on: Bool, devices: [BluetoothDevice]) -> String {
        let now = on ? devices.filter(\.connected) : []
        if !on {
            said = "Bluetooth off"
        } else if let before, let came = now.first(where: { new in !before.contains { $0.id == new.id } }) {
            said = came.name
        } else if let gone = before?.first(where: { old in !now.contains { $0.id == old.id } }) {
            said = "\(gone.name) disconnected"
        } else if !wasOn {
            said = "Bluetooth on"
        }
        (before, wasOn) = (now, on)
        return said
    }
}

/// The small window clear of every bar. It is drawn by hand, because it must appear at once and cost nothing while it is not there.
private final class PopUpWindow: NSPanel {
    private let config: Config, look: Drawing, gone: () -> Void
    private var rest: Timer?
    init(_ config: Config, _ theme: Theme, gone: @escaping () -> Void) {
        self.config = config
        self.gone = gone
        look = Drawing(config, theme)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Kalon pop-up"
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        hasShadow = config.flag("panel", "shadow")
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        contentView = look
        alphaValue = 0
        Rehearsal.hide(self)
    }
    override func constrainFrameRect(_ frame: NSRect, to: NSScreen?) -> NSRect { frame }
    func show(_ content: PopUpContent, bars: [Standing]) {
        look.content = content
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.holds(pointer: mouse) } ?? NSScreen.main
        let all = screen?.frame ?? .zero
        let size = look.wanted
        let away = config.num("panel", "distance")
        let free = Standing.free(all, notch: screen?.safeAreaInsets.top ?? 0, bars)
        let y =
            switch config.str("popups", "position") {
            case "center": all.midY - size.height / 2
            case "bottom": free.minY + away + 40
            default: free.maxY - away - 4 - size.height
            }
        setFrame(NSRect(x: (all.midX - size.width / 2).rounded(), y: y.rounded(), width: size.width, height: size.height), display: true)
        invalidateShadow()
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.12
            animator().alphaValue = 1
        }
        rest?.invalidate()
        rest = .scheduledTimer(withTimeInterval: config.num("popups", "seconds"), repeats: false) { [weak self] _ in self?.leave() }
    }
    private func leave() {
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.25
            animator().alphaValue = 0
        }) { [weak self] in
            if let self, self.rest?.isValid != true {
                self.orderOut(nil)
                self.gone()
            }
        }
    }

    private final class Drawing: NSView {
        var content = PopUpContent(icon: "") { didSet { needsDisplay = true } }
        private let config: Config, theme: Theme, font: NSFont
        init(_ config: Config, _ theme: Theme) {
            self.config = config
            self.theme = theme
            let name = config.root.get(["panel", "font"]) as? String ?? config.str("style", "font")
            font = Config.font(name, config.num("panel", "size"), .semibold)
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        private func words(_ text: String, _ role: String) -> NSAttributedString {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: theme.color(role), .paragraphStyle: style])
        }
        var wanted: NSSize { NSSize(width: content.level != nil ? 250 : min(420, 62 + ceil(words(content.words, "on_surface").size().width)), height: 46) }
        override func draw(_: NSRect) {
            let radius = min(bounds.height / 2, config.num("panel", "radius") + 4)
            let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
            theme.color(config.str("panel", "background")).withAlphaComponent(max(0.85, config.num("panel", "background_opacity"))).setFill()
            box.fill()
            theme.color(config.str("panel", "border")).setStroke()
            box.lineWidth = config.num("panel", "border_width")
            if box.lineWidth > 0 { box.stroke() }
            if let icon = Icons.image(content.icon, size: 16, color: theme.color(content.off ? "on_surface_variant" : "on_surface"), solid: true) {
                icon.draw(in: NSRect(x: 29 - icon.size.width / 2, y: bounds.midY - icon.size.height / 2, width: icon.size.width, height: icon.size.height))
            }
            guard let level = content.level else {
                let text = words(content.words, "on_surface")
                let high = text.size().height
                text.draw(in: NSRect(x: 48, y: bounds.midY - high / 2, width: bounds.width - 60, height: high))
                return
            }
            let track = NSRect(x: 50, y: bounds.midY - 3.5, width: bounds.width - 50 - 56, height: 7)
            theme.color("on_surface/0.14").setFill()
            NSBezierPath(roundedRect: track, xRadius: 3.5, yRadius: 3.5).fill()
            theme.color(content.off ? "on_surface_variant" : "primary").setFill()
            NSBezierPath(
                roundedRect: NSRect(x: track.minX, y: track.minY, width: max(7, track.width * CGFloat(min(1, max(0, level)))), height: 7), xRadius: 3.5,
                yRadius: 3.5
            ).fill()
            let number = words("\(Int((level * 100).rounded()))", "on_surface")
            let size = number.size()
            number.draw(at: NSPoint(x: bounds.maxX - 20 - size.width, y: bounds.midY - size.height / 2))
        }
    }
}
