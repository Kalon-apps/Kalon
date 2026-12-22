import Foundation

/// A long-running helper that reports by printing lines. Restarts if it dies.
final class LineProcess {
    private var process: Process?, buffer = Data(), wanted = false
    let launch: String, args: [String], onLine: (Data) -> Void
    var extra: [String: String] = [:], errors: URL?, onFail: ((Int) -> Void)?      // extensions only
    private var input: Pipe?, failures = 0
    static var environment: [String: String] = {
        var e = ProcessInfo.processInfo.environment
        e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:" + (e["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        return e
    }()
    init(_ launch: String, _ args: [String], onLine: @escaping (Data) -> Void) { self.launch = launch; self.args = args; self.onLine = onLine }
    func start() {
        guard process == nil else { return }
        wanted = true
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: launch); p.arguments = args; p.environment = Self.environment.merging(extra) { $1 }
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        if let e = errors { FileManager.default.createFile(atPath: e.path, contents: nil); p.standardError = FileHandle(forWritingAtPath: e.path); input = Pipe(); p.standardInput = input }
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.feed(d) }
        }
        p.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                guard let self, self.process === p, self.wanted, self.errors != nil, ended.terminationStatus != 0 else { return }
                self.failures += 1; self.onFail?(self.failures)
            }
            let wait = min(300, 2 * pow(4, Double(max(0, (self?.failures ?? 0)))))          // a broken extension is retried less and less often
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                guard let self, self.process === p else { return }
                self.process = nil; if self.wanted { self.start() }
            }
        }
        do { try p.run(); process = p } catch { NSLog("dbar: cannot start \(launch): \(error)") }
    }
    private func feed(_ d: Data) {
        guard wanted else { return }
        buffer.append(d)
        while let n = buffer.firstIndex(of: 10) {
            let line = buffer.subdata(in: buffer.startIndex..<n)
            buffer.removeSubrange(buffer.startIndex...n)
            if !line.isEmpty { onLine(line) }
        }
    }
    func send(_ line: Data) { if process?.isRunning == true { try? input?.fileHandleForWriting.write(contentsOf: line + [10]) } }
    func stop() { wanted = false; process?.terminate(); process = nil; buffer = Data() }
}

func run(_ launch: String, _ args: [String], done: ((Data) -> Void)? = nil) {
    DispatchQueue.global(qos: .userInitiated).async {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: launch); p.arguments = args; p.environment = LineProcess.environment
        p.standardOutput = done == nil ? FileHandle.nullDevice : pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        guard let done else { p.waitUntilExit(); return }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        DispatchQueue.main.async { done(d) }
    }
}
