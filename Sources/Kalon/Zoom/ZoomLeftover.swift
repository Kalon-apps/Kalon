import Foundation

/// Remembers that Kalon has made the screen larger, in case it ends without taking that back. It is written before the screen changes.
struct ZoomLeftover {
    /// Between which two sizes the screen was, so that a zoom the person made with macOS can be told from it.
    let read: () -> [Double]?, write: ([Double]?) -> Void

    static let kept = ZoomLeftover(
        read: { UserDefaults.standard.array(forKey: key) as? [Double] },
        write: {
            UserDefaults.standard.set($0, forKey: key)
            UserDefaults.standard.synchronize()  // it has to be there also when the next moment is the last one
        })
    private static let key = "zoom left on"

    var isSet: Bool { read() != nil }
    func note(_ from: CGFloat, _ to: CGFloat) { write([min(from, to), max(from, to)].map { Double($0) }) }
    func clear() { if isSet { write(nil) } }
    /// Whether a screen of this size may be Kalon's doing.
    func fits(_ factor: CGFloat) -> Bool {
        guard let range = read(), range.count == 2 else { return false }
        return Double(factor) >= range[0] - 0.01 && Double(factor) <= range[1] + 0.01
    }
}
