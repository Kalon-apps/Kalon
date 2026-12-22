import Foundation

/// Functions and classes macOS has but does not document. Each may be missing in a later version, so everything here can say no.
enum PrivateCall {
    static func function<T>(_ library: String, _ name: String, as _: T.Type) -> T? {
        dlopen(library, RTLD_NOW).flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: T.self) }
    }
    static func object(_ library: String, _ name: String) -> NSObject? {
        _ = dlopen(library, RTLD_NOW)
        return (NSClassFromString(name) as? NSObject.Type)?.init()
    }
}
extension NSObject {
    /// The code behind a method, for methods that take or give plain numbers.
    func method<T>(_ name: String, as _: T.Type) -> T? {
        let selector = NSSelectorFromString(name)
        return responds(to: selector) ? unsafeBitCast(self.method(for: selector), to: T.self) : nil
    }
}
