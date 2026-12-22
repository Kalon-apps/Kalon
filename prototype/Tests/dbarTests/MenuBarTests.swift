import AppKit
import Testing

@testable import dbar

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
        #expect(ActivityLog.read(Data(#"{"eventMessage":"Active activity attributions changed to []"}"#.utf8)) == [:])
        #expect(ActivityLog.read(Data(#"{"count":0,"finished":1}"#.utf8)) == nil && ActivityLog.read(Data("Filtering".utf8)) == nil)
    }
    @Test func helpersAreNamedAfterTheirApp() {
        #expect(
            AppName.of(path: "/Applications/Zoom.app/Contents/Frameworks/cpthost.app/Contents/MacOS/x") == "Zoom" && AppName.of(path: "/usr/bin/sox") == "sox")
        #expect(AppName.of(bundle: "com.apple.finder.helper.deep") == "Finder")
    }
}
