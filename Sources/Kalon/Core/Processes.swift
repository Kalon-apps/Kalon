import Foundation

/// The environment the person's own commands start with. Apps opened from Finder do not know where Homebrew is.
let helperEnvironment: [String: String] = {
    var all = ProcessInfo.processInfo.environment
    all["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:" + (all["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
    return all
}()

/// One running program and everything it starts. Stopping it stops all of them.
/// Nothing here waits, so a program that hangs holds up nobody else.
final class Child {
    struct Recipe {
        var program: String, arguments: [String] = []
        var folder: String? = nil
        var environment = helperEnvironment
    }
    private let process = Process(), output = Pipe(), errors = Pipe(), input = Pipe()
    private(set) var began = Date()
    var id: pid_t { process.processIdentifier }
    /// Ended by itself and was told, or stopped.
    private(set) var over = false
    private var reading = 0, status: Int32?, ended: ((Int32) -> Void)?

    /// `heard` and `complained` get what it prints, and `ended` its exit status, all on the main queue. `nil` when it cannot start.
    init?(_ recipe: Recipe, heard: ((Data) -> Void)?, complained: ((Data) -> Void)? = nil, ended: @escaping (Int32) -> Void) {
        process.executableURL = URL(fileURLWithPath: recipe.program)
        process.arguments = recipe.arguments
        process.environment = recipe.environment
        if let folder = recipe.folder, FileManager.default.fileExists(atPath: folder) { process.currentDirectoryURL = URL(fileURLWithPath: folder) }
        process.standardInput = input
        process.standardOutput = heard == nil ? FileHandle.nullDevice : output
        process.standardError = complained == nil ? FileHandle.nullDevice : errors
        self.ended = ended
        for (pipe, heard) in [(errors, complained), (output, heard)] {
            guard let heard else { continue }
            reading += 1
            read(pipe, heard) { [weak self] in
                self?.reading -= 1
                self?.finish()
            }
        }
        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async {
                self?.status = process.terminationStatus
                self?.finish()
                // A program left behind in the background may keep the output open for ever.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    self?.reading = 0
                    self?.finish()
                }
            }
        }
        do { try process.run() } catch {
            NSLog("Kalon: cannot start \(recipe.program): \(error.localizedDescription)")
            release()
            return nil
        }
    }
    deinit { stop() }

    /// In order, but never on the caller's time: a helper that is busy talking itself does not listen, and both would wait for ever.
    private let mail = DispatchQueue(label: "kalon mail")
    func send(_ line: Data) { mail.async { [input] in try? input.fileHandleForWriting.write(contentsOf: line + [10]) } }
    func closeInput() { mail.async { [input] in try? input.fileHandleForWriting.close() } }
    /// Asks it to end, and insists a moment later.
    func stop() {
        guard !over else { return }
        over = true
        ended = nil
        release()
        let id = process.processIdentifier
        guard id > 0 else { return }
        Self.signal(id, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { Self.signal(id, SIGKILL) }
    }
    /// macOS gives each of these a group of its own, so the whole family hears it.
    private static func signal(_ id: pid_t, _ number: Int32) { if getpgid(id) == id || kill(-id, 0) == 0 { kill(-id, number) } else { kill(id, number) } }

    /// Handing over waits for the main queue, so a flood slows its sender down instead of filling the memory.
    private func read(_ pipe: Pipe, _ heard: @escaping (Data) -> Void, end: @escaping () -> Void) {
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                DispatchQueue.main.async(execute: end)
                return
            }
            DispatchQueue.main.sync { if let self, !self.over { heard(data) } }
        }
    }
    private func finish() {
        guard let status, reading <= 0, !over else { return }
        over = true
        let done = ended
        ended = nil
        release()
        done?(status)
    }
    private func release() { for pipe in [output, errors] { pipe.fileHandleForReading.readabilityHandler = nil } }
}

/// Programs that run once and are waited for.
private var once: [ObjectIdentifier: Child] = [:]

/// Runs a program once. `done` gets what it printed, on the main queue, or what there was when its time was up.
@discardableResult
func run(_ program: String, _ arguments: [String], folder: String? = nil, limit: Double = 60, done: ((Data) -> Void)? = nil) -> Child? {
    var output = Data()
    var child: Child!
    func finish() {
        once[ObjectIdentifier(child)] = nil
        let all = output
        output = Data()  // the time limit below holds on to this for as long as it runs
        done?(all)
    }
    child = Child(
        .init(program: program, arguments: arguments, folder: folder),
        heard: done == nil
            ? nil
            : { data in
                output += data
                if output.count > 8 << 20 {
                    child.stop()
                    finish()
                }  // nobody shows eight megabytes
            }
    ) { _ in finish() }
    guard let child else {
        done?(Data())
        return nil
    }
    child.closeInput()
    once[ObjectIdentifier(child)] = child
    // A command nobody waits for may take as long as it likes.
    if done != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak child] in
            if let child, once[ObjectIdentifier(child)] != nil {
                // Who stopped it before wants no answer from it any more.
                if child.over { return once[ObjectIdentifier(child)] = nil }
                child.stop()
                finish()
            }
        }
    }
    return child
}

/// Runs a program only for its verdict. -1 when it cannot run or takes too long. `complained` gets its reasons, before the verdict.
func run(
    status program: String, _ arguments: [String], extra: [String: String] = [:], limit: Double = 5, complained: ((Data) -> Void)? = nil,
    _ done: @escaping (Int32) -> Void
) {
    var child: Child?
    func finish(_ status: Int32) {
        if let old = child {
            child = nil
            once[ObjectIdentifier(old)] = nil
            done(status)
        }
    }
    let recipe = Child.Recipe(program: program, arguments: arguments, environment: helperEnvironment.merging(extra) { $1 })
    child = Child(recipe, heard: nil, complained: complained) { finish($0) }
    guard let child else {
        done(-1)
        return
    }
    child.closeInput()
    once[ObjectIdentifier(child)] = child
    DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak child] in
        if let child, once[ObjectIdentifier(child)] != nil {
            child.stop()
            finish(-1)
        }
    }
}

/// A helper that stays running and reports by printing lines. Unless told otherwise it is started again if it dies, less and less often if it keeps failing.
final class LineProcess {
    /// Called each time the helper starts, also after it ended by itself.
    var started: (() -> Void)?
    /// Called when the helper ended with an error, once its log is written.
    var failed: (() -> Void)?
    /// Called when it ended by itself, for whatever reason.
    var finished: (() -> Void)?

    private let recipe: Child.Recipe, log: LogFile?, restarts: Bool, heard: (Data) -> Void
    var isRunning: Bool { child != nil }
    var id: pid_t? { child?.id }
    private var child: Child?, buffer = Data(), failures = 0, wanted = false, flood = (since: Date(), bytes: 0)
    private static let longestLine = 4 << 20  // a cover picture fits
    private static let mostInTenSeconds = 24 << 20

    init(_ recipe: Child.Recipe, log: URL? = nil, restarts: Bool = true, heard: @escaping (Data) -> Void) {
        self.recipe = recipe
        self.log = log.map(LogFile.init)
        self.restarts = restarts
        self.heard = heard
    }
    func start() {
        wanted = true
        if child == nil { launch() }
    }
    func stop() {
        wanted = false
        child?.stop()
        child = nil
        buffer = Data()
        failures = 0
    }
    func send(_ line: Data) { child?.send(line) }

    private func launch() {
        log?.empty()
        buffer = Data()
        flood = (Date(), 0)
        child = Child(recipe, heard: { [weak self] in self?.feed($0) }, complained: log.map { log in { log.add($0) } }) { [weak self] in self?.ended($0) }
        if child == nil { ended(127) } else { started?() }
    }
    private func ended(_ status: Int32) {
        // One that ran well for a while gets a fresh start; one that ends at once does not run in circles.
        failures = Date().timeIntervalSince(child?.began ?? Date()) > 60 ? 1 : failures + 1
        child = nil
        finished?()
        guard restarts, wanted else { return }
        if status != 0 { failed?() }
        DispatchQueue.main.asyncAfter(deadline: .now() + min(300, 2 * pow(4, Double(failures - 1)))) { [weak self] in
            if let self, self.wanted, self.child == nil { self.launch() }
        }
    }
    private func feed(_ data: Data) {
        if Date().timeIntervalSince(flood.since) > 10 { flood = (Date(), 0) }
        flood.bytes += data.count
        if flood.bytes > Self.mostInTenSeconds {
            log?.add(Data("\nIt printed far too much and was stopped.".utf8))
            child?.stop()
            failures = max(failures, 3)
            ended(1)
            return
        }
        buffer.append(data)
        let mine = child
        while let end = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer.removeSubrange(...end)
            if !line.isEmpty { heard(line) }
            if child !== mine { return }  // stopped by what it said
        }
        if buffer.count > Self.longestLine { buffer = Data() }
    }
}

/// What a helper complains about. It starts over when it gets long.
final class LogFile {
    let url: URL
    private var size = 0
    init(_ url: URL) { self.url = url }
    func empty() {
        size = 0
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data().write(to: url, options: .atomic)  // in place of whatever is there, never through a link
    }
    func add(_ data: Data) {
        if size + data.count > 256 << 10 { empty() }
        guard let file = try? FileHandle(forWritingTo: url) else { return }
        defer { try? file.close() }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: data.prefix(256 << 10))
        size += data.count
    }
}
