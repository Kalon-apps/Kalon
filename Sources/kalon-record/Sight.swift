import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

/// What to take pictures of.
enum Target {
    case display(CGDirectDisplayID)
    /// Part of a display, in its points, counted from its top left.
    case region(CGDirectDisplayID, CGRect)
    case window(CGWindowID)
}

/// A display, a region or a window as macOS wants it named, for a film or a screenshot.
struct Sight {
    let filter: SCContentFilter
    /// The same with the program of the closing menu in it, for when the menu is gone.
    private(set) var later: SCContentFilter?
    /// The region, in points of its display.
    private(set) var part: CGRect?
    private(set) var window: CGWindowID?
    /// How large it is in dots, and how many of them make a point.
    let size: CGSize, scale: CGFloat

    init(_ target: Target, _ plan: Plan) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        // This program's own frames and words are never in a picture, so nothing has to be waited for until they are gone.
        // The menu it was started from may still be closing: its program's windows stay out at first.
        func windows(of programs: [pid_t]) -> [SCWindow] {
            content.windows.filter { window in window.owningApplication.map { programs.contains($0.processID) } ?? false }
        }
        let own = [getpid()], first = own + [plan.closing].compactMap { $0 }
        switch target {
        case .display(let id), .region(let id, _):
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw Problem("The display is gone.") }
            filter = SCContentFilter(display: display, excludingWindows: windows(of: first))
            if first != own { later = SCContentFilter(display: display, excludingWindows: windows(of: own)) }
            if case .region(_, let box) = target { part = box.intersection(CGRect(origin: .zero, size: filter.contentRect.size)) }
        case .window(let id):
            guard let one = content.windows.first(where: { $0.windowID == id }) else { throw Problem("The window is gone.") }
            filter = SCContentFilter(desktopIndependentWindow: one)
            window = id
        }
        let points = part?.size ?? filter.contentRect.size
        guard points.width >= 2, points.height >= 2 else {
            throw Problem("There is nothing to \(plan.shot ? "take a screenshot of" : "record") there.")
        }
        scale = CGFloat(filter.pointPixelScale)
        size = CGSize(width: points.width * scale, height: points.height * scale)
    }
}
