import AppKit
import Testing

@testable import Kalon

@MainActor @Suite struct AppIcons {
    private func draw(_ size: Int = 40, _ paint: (CGContext) -> Void) -> CGImage {
        let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paint(context)
        return context.makeImage()!
    }
    @Test func aMarkOnAColouredBoxStaysReadable() {
        let picture = draw {
            $0.setFillColor(CGColor(red: 1, green: 0.8, blue: 0.2, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
            $0.setFillColor(CGColor(gray: 0.05, alpha: 1))
            $0.fill(CGRect(x: 15, y: 15, width: 10, height: 10))
        }
        let shape = Pixels(Pixels(picture)!.shape()!)!
        #expect(shape.alpha(3, 3) > 200 && shape.alpha(20, 20) < 60)
    }
    /// A black star, and beside it a yellow badge with a number.
    @Test func aDarkMarkBesideABrightBadgeStays() {
        let picture = draw {
            $0.setFillColor(CGColor(gray: 0, alpha: 1))
            $0.fill(CGRect(x: 2, y: 15, width: 8, height: 10))
            $0.setFillColor(CGColor(red: 1, green: 0.8, blue: 0.2, alpha: 1))
            $0.fill(CGRect(x: 14, y: 5, width: 24, height: 30))
            $0.setFillColor(CGColor(gray: 1, alpha: 1))
            $0.fill(CGRect(x: 24, y: 15, width: 4, height: 10))
        }
        let shape = Pixels(Pixels(picture)!.shape()!)!
        #expect(shape.alpha(5, 20) > 200 && shape.alpha(17, 20) > 200 && shape.alpha(26, 20) < 60)
    }
    @Test func aFaintCopyGetsItsStrengthBack() {
        let faint = draw {
            $0.setAlpha(0.1)
            $0.setFillColor(CGColor(gray: 0, alpha: 1))
            $0.fill(CGRect(x: 5, y: 5, width: 10, height: 10))
            $0.setFillColor(CGColor(gray: 0, alpha: 0.4))
            $0.fill(CGRect(x: 25, y: 5, width: 10, height: 10))
        }
        let strong = Pixels(Pixels(faint)!.strengthened()!)!
        #expect(strong.alpha(10, 30) == 255 && abs(Int(strong.alpha(30, 30)) - 102) < 12 && strong.alpha(20, 20) == 0)
        #expect(Pixels(Pixels(draw { _ in })!.strengthened()!)?.alpha(20, 20) == 0)  // nothing there stays nothing
    }
    @Test func oneCopyIsCutIntoItsIcons() {
        let all = draw(40) {
            $0.setFillColor(CGColor(gray: 0, alpha: 1))
            $0.fill(CGRect(x: 20, y: 0, width: 20, height: 40))
        }
        let left = MenuBarArt.Window(number: 1, name: "a", frame: CGRect(x: 500, y: 0, width: 10, height: 20))
        let right = MenuBarArt.Window(number: 2, name: "b", frame: CGRect(x: 510, y: 0, width: 10, height: 20))
        let found = MenuBarArt.cut(all, [right, left])
        #expect(found.map(\.window) == [right, left] && found.map { $0.picture.width } == [20, 20])
        #expect(Pixels(found[0].picture)!.alpha(10, 10) == 255 && Pixels(found[1].picture)!.alpha(10, 10) == 0)
    }
    /// An app greys its icon to say "off". The strength of a copy is measured over all icons together, or every grey one would look on.
    /// macOS draws ordinary icons not quite black either, and those should be as strong as Kalon's own.
    @Test func aGreyIconStaysGrey() {
        let strengths = [1, 0.85, 0.4]
        let faint = draw(30) {
            $0.setAlpha(0.1)
            for (index, strength) in strengths.enumerated() {
                $0.setFillColor(CGColor(gray: 0, alpha: strength))
                $0.fill(CGRect(x: index * 10, y: 0, width: 10, height: 30))
            }
        }
        let windows = [0.0, 5, 10].map { MenuBarArt.Window(number: Int($0), name: "a", frame: CGRect(x: $0, y: 0, width: 5, height: 15)) }
        let found = MenuBarArt.cut(faint, windows).map { Int(Pixels($0.picture)!.alpha(5, 5)) }
        #expect(found[0] == 255 && found[1] == 255 && abs(found[2] - 102) < 12, "\(found)")
    }
    @Test func onlyTheMainScreensIconsCount() {
        func window(_ x: Double, _ y: Double = 0, layer: Int = 25) -> Table {
            [
                kCGWindowLayer as String: layer, kCGWindowNumber as String: Int(x), kCGWindowName as String: "a",
                kCGWindowBounds as String: ["X": x, "Y": y, "Width": 30.0, "Height": 24.0] as NSDictionary,
            ]
        }
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 600)
        #expect(MenuBarArt.windows([window(900), window(1900), window(-50), window(800, 40), window(700, layer: 3)], on: screen).map(\.number) == [900])
        #expect(MenuBarArt.capture([]).isEmpty)
    }
    @Test func anUpdatedAppGetsANewPicture() {
        let old = Date(timeIntervalSince1970: 100)
        let new = Date(timeIntervalSince1970: 200)
        #expect(MenuBarArt.isGood(new, for: old) && !MenuBarArt.isGood(old, for: new) && !MenuBarArt.isGood(nil, for: old) && MenuBarArt.isGood(old, for: nil))
    }
    @Test func aPlainIconKeepsItsShape() {
        let picture = draw {
            $0.setFillColor(CGColor(gray: 0, alpha: 1))
            $0.fillEllipse(in: CGRect(x: 5, y: 5, width: 30, height: 30))
            $0.setFillColor(CGColor(gray: 0, alpha: 0.3))
            $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        let pixels = Pixels(picture)!
        let shape = Pixels(Pixels(picture)!.shape()!)!
        #expect(pixels.isColourless)
        for (x, y) in [(20, 20), (2, 37), (38, 2)] { #expect(abs(Int(shape.alpha(x, y)) - Int(pixels.alpha(x, y))) < 3) }
    }
    @Test func emptySpaceIsCutAway() {
        let cut = MenuBarArt.trimmed(
            draw {
                $0.setFillColor(CGColor(gray: 0, alpha: 1))
                $0.fill(CGRect(x: 10, y: 5, width: 12, height: 20))
            })
        #expect(cut?.width == 12 && cut?.height == 20 && MenuBarArt.trimmed(draw { _ in }) == nil)
    }
    /// The bar draws the icons again only when one of these is different.
    @Test func whatIsShownOfAnIconIsNoticed() {
        func icon(_ name: String = "A", pid: pid_t = 1, hint: String = "Connected", title: String = "", updated: Date? = nil) -> [String] {
            MenuBarIcon(
                id: "a#0", name: name, bundle: "a", pid: pid, index: 0, element: AXUIElementCreateSystemWide(), hint: hint, title: title, updated: updated
            ).facts
        }
        #expect(icon() == icon())
        for other in [icon("B"), icon(pid: 2), icon(hint: "Off"), icon(title: "wifi"), icon(updated: Date())] { #expect(icon() != other) }
    }
    @Test func aNewPictureOfAnIconIsShownAndTheSameOneIsNotDrawnAgain() {
        let heard = Source.heard
        MenuBarArt.elsewhere = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-icons-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: MenuBarArt.folder)
            (MenuBarArt.elsewhere, Source.heard) = (nil, heard)
        }
        func picture(_ gray: CGFloat) -> CGImage {
            draw {
                $0.setFillColor(CGColor(gray: gray, alpha: 1))
                $0.fill(CGRect(x: 10, y: 10, width: 12, height: 12))
            }
        }
        let icon = MenuBarIcon(id: "a#0", name: "A", bundle: "a", pid: 1, index: 0, element: AXUIElementCreateSystemWide(), hint: "")
        let source = MenuBarIconsSource()
        source.peeks = false
        var redrawn = 0
        Source.heard = { if $0 === source { redrawn += 1 } }
        let none = MenuBarArt.dates(of: icon)
        source.take([icon])
        source.take([icon])
        #expect(redrawn == 1 && source.icons.first?.picture == nil)

        #expect(MenuBarArt.keep(picture(0), for: icon))
        let first = MenuBarArt.dates(of: icon)
        source.take([icon])
        source.take([icon])
        #expect(first != none && redrawn == 2 && source.icons.first?.picture != nil)

        #expect(MenuBarArt.keep(picture(1), for: icon))
        source.take([icon])
        #expect(MenuBarArt.dates(of: icon) != first && redrawn == 3)
    }
    @Test func aSecondIconIsNotMistakenForTheFirst() {
        #expect(MenuBarIcon.name("a.b", 0, of: 1) == "a.b#0" && MenuBarIcon.name("a.b", 0, of: 2) != MenuBarIcon.name("a.b", 0, of: 1))
        let two = MenuBarIcon(id: MenuBarIcon.name("a", 0, of: 2), name: "", bundle: "a", pid: 1, index: 0, element: AXUIElementCreateSystemWide(), hint: "")
        let one = MenuBarIcon(id: MenuBarIcon.name("a", 0, of: 1), name: "", bundle: "a", pid: 1, index: 0, element: AXUIElementCreateSystemWide(), hint: "")
        #expect(one.isAlone && !two.isAlone)
    }
    @Test func wordsThatChangeAreWorthReading() {
        func icon(_ words: String?) -> MenuBarIcon {
            MenuBarIcon(id: "a#0", name: "A", bundle: "a", pid: 1, index: 0, element: AXUIElementCreateSystemWide(), hint: "", words: words)
        }
        #expect(icon("41°").saysMore(than: icon("40°")) && !icon("41°").saysMore(than: icon("41°")) && !icon("41°").saysMore(than: icon(nil)))
    }
    @Test func eachIconFindsItsOwnWindow() {
        func icon(_ bundle: String) -> MenuBarIcon {
            MenuBarIcon(id: bundle + "#0", name: "x", bundle: bundle, pid: 1, index: 0, element: AXUIElementCreateSystemWide(), hint: "")
        }
        let windows = [
            MenuBarArt.Window(number: 1, name: "com.a", frame: CGRect(x: 100, y: 0, width: 30, height: 33)),
            .init(number: 2, name: "Item-0", frame: CGRect(x: 130, y: 0, width: 30, height: 33)),
            .init(number: 3, name: "Item-0", frame: CGRect(x: 160, y: 0, width: 30, height: 33)),
        ]
        #expect(MenuBarArt.window(of: icon("com.a"), middle: 900, among: windows, alone: true)?.number == 1)
        #expect(MenuBarArt.window(of: icon("com.b"), middle: 146, among: windows, alone: true)?.number == 2)
        #expect(MenuBarArt.window(of: icon("com.b"), middle: 400, among: windows, alone: true) == nil)
        #expect(MenuBarArt.window(of: icon("com.a"), middle: 175, among: windows, alone: false)?.number == 3)  // an app with two icons
    }
}

@MainActor @Suite struct WhoIsListening {
    @Test func readsMacOSsOwnLine() {
        let line = Data(
            #"{"eventMessage":"Active activity attributions changed to [\"cam:us.zoom.xos\", \"mic:us.zoom.xos\", \"mic:com.obs\", \"mic:us.zoom.xos\"]"}"#.utf8
        )
        #expect(ActivityLog.read(line) { $0 } == ["cam": ["us.zoom.xos"], "mic": ["us.zoom.xos", "com.obs"]])
        #expect(ActivityLog.read(Data(#"{"eventMessage":"Active activity attributions changed to [\"cam:a.b\"] (now)"}"#.utf8)) { $0 } == ["cam": ["a.b"]])
        #expect(ActivityLog.read(Data(#"{"eventMessage":"Active activity attributions changed to []"}"#.utf8)) == [:])
        // Kalon copies the icons of the menu bar for a moment, and its own recordings have the red dot. The person is warned of others.
        let own = Data(#"{"eventMessage":"Active activity attributions changed to [\"scr:dev.kalon.Kalon\", \"scr:com.obs\", \"cam:dev.kalon.Kalon\"]"}"#.utf8)
        #expect(ActivityLog.read(own) { $0 } == ["scr": ["com.obs"], "cam": ["dev.kalon.Kalon"]])
        #expect(ActivityLog.read(Data(#"{"count":0,"finished":1}"#.utf8)) == nil && ActivityLog.read(Data("Filtering".utf8)) == nil)
    }
    @Test func kalonsOwnHelpersAreNotSpies() { #expect(AppName.isOurs(getpid()) && !AppName.isOurs(getppid()) && !AppName.isOurs(1)) }
    @Test func helpersAreNamedAfterTheirApp() {
        #expect(
            AppName.of(path: "/Applications/Zoom.app/Contents/Frameworks/cpthost.app/Contents/MacOS/x") == "Zoom" && AppName.of(path: "/usr/bin/sox") == "sox")
        #expect(AppName.of(bundle: "com.apple.finder.helper.deep") == "Finder")
        // Safari's sound comes from a program deep inside macOS.
        let helper = "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU"
        #expect(AppName.app(in: helper) == nil && AppName.app(in: "/Applications/Zoom.app/Contents/Frameworks/cpthost.app/x") == "/Applications/Zoom.app")
    }
}

/// A copy of the menu bar waits for the pointer to leave it, and nobody listens to the pointer for longer than that.
@MainActor @Suite struct ACopyWaitsForThePointer {
    @Test func untilItIsAway() {
        var (isAway, done) = (false, 0)
        let wait = PointerAway({ isAway }) { done += 1 }
        wait.moved()
        #expect(wait.isListening && done == 0)
        isAway = true
        wait.moved()
        wait.moved()
        #expect(!wait.isListening && done == 1)
    }
}
