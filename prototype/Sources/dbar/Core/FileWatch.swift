import Foundation

/// Tells once, shortly after the last change, when any of these files or folders change.
/// Folders catch editors that replace a file; files catch tools that write into it.
final class FileWatch {
    private var sources: [DispatchSourceFileSystemObject] = [], pending: DispatchWorkItem?
    private let delay: Double, heard: () -> Void

    init(_ urls: [URL], delay: Double = 0.12, heard: @escaping () -> Void) {
        self.delay = delay
        self.heard = heard
        for path in Set(urls.flatMap { [$0.path, $0.real.path] }) {
            let handle = Darwin.open(path, O_EVTONLY | O_CLOEXEC)
            guard handle >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: [.write, .extend, .rename, .delete], queue: .main)
            source.setEventHandler { [weak self] in self?.soon() }
            source.setCancelHandler { Darwin.close(handle) }
            source.resume()
            sources.append(source)
        }
    }
    deinit {
        sources.forEach { $0.cancel() }
        pending?.cancel()
    }

    private func soon() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.heard() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
