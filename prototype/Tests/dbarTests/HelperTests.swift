import Foundation
import Testing
@testable import dbar

/// Waits without holding up the main queue, which is where helpers report.
@MainActor func wait(_ seconds: Double = 5, until ready: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { if ready() { return true }; try? await Task.sleep(for: .milliseconds(15)) }
    return ready()
}
private func running(_ mark: String) -> Int {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); process.arguments = ["-f", mark]; process.standardOutput = pipe
    try! process.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
    return String(decoding: data, as: UTF8.self).split(separator: "\n").count
}

@Suite(.serialized) @MainActor struct Helpers {
    @Test func aCommandReportsWhatItPrinted() async {
        var got: String?
        run("/bin/sh", ["-c", "echo hello; echo wrong >&2"]) { got = String(decoding: $0, as: UTF8.self) }
        #expect(await wait { got != nil }); #expect(got == "hello\n")
        got = nil; run("/no/such/program", []) { got = String(decoding: $0, as: UTF8.self) }; #expect(got == "")
    }
    @Test func aHangingCommandIsStoppedWithItsChildren() async {
        var done = false
        run("/bin/sh", ["-c", "sleep 61.234 & sleep 61.234"], limit: 0.4) { _ in done = true }
        #expect(await wait { done }); #expect(await wait { running("sleep 61.234") == 0 })
    }
    @Test func aProgramLeftInTheBackgroundIsNotWaitedFor() async {
        var done = false; let start = Date()
        run("/bin/sh", ["-c", "sleep 3.217 & echo ok"]) { _ in done = true }
        #expect(await wait(2) { done }); #expect(Date().timeIntervalSince(start) < 1.5)
    }
    @Test func manyHangingCommandsBlockNobody() async {
        var stuck: [Child?] = []; for _ in 0..<80 { stuck.append(run("/bin/sleep", ["62.345"], limit: 3) { _ in }) }
        var done = false; run("/bin/echo", ["hi"]) { _ in done = true }
        #expect(await wait(1.5) { done }); stuck.forEach { $0?.stop() }
        #expect(await wait { running("sleep 62.345") == 0 })
    }
    @Test func aSlowScriptNeverPilesUp() async throws {
        let home = Home(), feeder = ScriptFeeder("x", try home.config("[bar]\nleft=[\"x\"]\n[widget.x]\nrun = \"sleep 63.456\"\nevery = 0.5\n"))
        feeder.start(); try await Task.sleep(for: .seconds(2.2))
        #expect(running("^sleep 63.456") == 1); feeder.stop(); #expect(await wait { running("sleep 63.456") == 0 })
    }
    @Test func aFloodIsStoppedAndTheRestGoesOn() async {
        var lines = 0, failed = false
        let helper = LineProcess(.init(program: "/usr/bin/yes")) { _ in lines += 1 }
        helper.failed = { failed = true }; helper.start()
        #expect(await wait(20) { failed }); #expect(await wait { running("/usr/bin/yes") == 0 }); helper.stop()
    }
    @Test func aHelperThatEndedCanStillBeSentTo() async {
        let helper = LineProcess(.init(program: "/usr/bin/true"), restarts: false) { _ in }; var over = false; helper.finished = { over = true }
        signal(SIGPIPE, SIG_IGN); helper.start(); for _ in 0..<50 { helper.send(Data(repeating: 65, count: 4096)); try? await Task.sleep(for: .milliseconds(2)) }
        #expect(await wait { over })
    }
    @Test func aFailingHelperIsTriedLessAndLess() async throws {
        var starts = 0
        let helper = LineProcess(.init(program: "/bin/sh", arguments: ["-c", "echo on; exit 1"])) { _ in starts += 1 }
        helper.start(); try await Task.sleep(for: .seconds(4)); helper.stop(); #expect(starts == 2)
    }
}

@Suite(.serialized) @MainActor struct Extensions {
    init() { ExtensionFeeder.host = Project.folder.appendingPathComponent(".build/debug/dbar-lua"); _ = Project.ready }

    /// Runs a small extension and gives back what it showed.
    private func show(_ code: String, permissions: [String] = [], approve: Bool = true, seconds: Double = 5, until ready: ((Feed) -> Bool)? = nil, then act: ((ExtensionFeeder) -> Void)? = nil) async -> Feed? {
        let home = Home(), id = "test-\(UUID().uuidString.prefix(8))"
        home.write("name = \"Test\"\npermissions = \(TomlEdit.literal(permissions as [Any]))\n", to: "extensions/\(id)/extension.toml"); home.write(code, to: "extensions/\(id)/main.lua")
        let ext = Extension.installed(id, home.folder)!; if approve { ext.approve() }
        let feeder = ExtensionFeeder(ext, Config(user: [:], dir: home.folder)); feeder.start()
        defer { feeder.stop(); ext.forgetApproval(); FeedSource.shared.forget(id); try? FileManager.default.removeItem(at: ext.data) }
        if let act { _ = await wait { FeedSource.shared.feeds[id] != nil }; act(feeder) }
        _ = await wait(seconds) { FeedSource.shared.feeds[id].map { ready?($0) ?? true } ?? false }
        return FeedSource.shared.feeds[id]
    }
    @Test func showsAndHears() async {
        #expect(await show("dbar.show { text = 'hi', color = 'primary' }")?.text == "hi")
        let heard = await show("dbar.on('go', function(v) dbar.show { text = 'got ' .. v } end)\ndbar.show { text = 'ready' }", until: { $0.text.hasPrefix("got") }) { $0.send("go", 0.5) }
        #expect(heard?.text == "got 0.5")
    }
    @Test func aTimerMadeInATimerFires() async {
        #expect(await show("dbar.after(0.1, function() dbar.after(0.1, function() dbar.show { text = 'inner' } end) end)")?.text == "inner")
    }
    @Test func oneMistakeIsNotTheEnd() async {
        #expect(await show("local n = 0\ndbar.every(0.05, function() n = n + 1; if n == 2 then local x = nil; x.y = 1 end; dbar.show { text = tostring(n) } end)", until: { Int($0.text) ?? 0 > 4 })?.text.isEmpty == false)
        let always = await show("dbar.every(0.05, function() error('no luck') end)", until: { !$0.panel.isEmpty })
        #expect(always?.color == "error" && always?.panel.contains { ($0["text"] as? String)?.contains("no luck") == true } == true)
    }
    @Test func badValuesDoNoHarm() async {
        let feed = await show("dbar.show { text = string.rep('x', 5000), color = '/', panel = { { type = 'progress', value = 1/0 }, { type = 'slider', value = 1e300 } } }")
        #expect(feed != nil && feed!.text.count <= 301 && feed!.color == nil && feed!.panel.count == 2)
    }
    @Test func nothingOfThePersonLeaksIn() async {
        setenv("MY_SECRET_TOKEN", "abc", 1)
        #expect(await show("dbar.show { text = 'token ' .. tostring(os.getenv('MY_SECRET_TOKEN')) }")?.text == "token nil")
    }
    @Test(arguments: [("io.open(os.getenv('HOME') .. '/.zshrc')", "home"), ("io.open(os.getenv('HOME') .. '/dbar-test-x', 'w')", "write"), ("io.open('/tmp/dbar-test-x', 'w')", "tmp"), ("io.popen('echo x'):read('a') ~= ''", "run"), ("os.execute('/usr/bin/open -a Calculator')", "open"), ("io.open('/Users')  and io.open('/etc/passwd')", "etc")])
    func theSandboxRefuses(_ code: String, _ name: String) async {
        let feed = await show("local ok, r = pcall(function() return \(code) end)\ndbar.show { text = (ok and r) and 'allowed' or 'refused' }")
        #expect(feed?.text == "refused", "\(name): \(feed?.text ?? "nothing")")
    }
    @Test func itsOwnDataIsAllowed() async {
        #expect(await show("dbar.save { n = 3, list = { 1, 2 } }\ndbar.show { text = tostring(dbar.load().n) .. #dbar.load().list }")?.text == "32")
    }
    @Test func runsOnlyAfterAYes() async {
        let feed = await show("dbar.show { text = 'ran' }", permissions: ["network"], approve: false)
        #expect(feed?.text == "" && feed?.panel.contains { ($0["text"] as? String) == "Use the internet" } == true)
        #expect(await show("dbar.show { text = dbar.run('echo yes') }", permissions: ["commands"])?.text.hasPrefix("yes") == true)
    }
    @Test func theInternetWorksWhenAllowed() async {
        let feed = await show("local out = dbar.http('https://example.com'); dbar.show { text = (out or ''):match('Example Domain') or 'nothing' }", permissions: ["network"], seconds: 15)
        #expect(feed?.text == "Example Domain")
    }
    @Test func theStoreExtensionsStart() async throws {
        for folder in try FileManager.default.contentsOfDirectory(at: Project.store.appendingPathComponent("extensions"), includingPropertiesForKeys: nil) {
            let ext = Extension(folder)!, code = try String(contentsOf: folder.appendingPathComponent("main.lua"), encoding: .utf8)
            var defaults = "dbar.settings = {}\n"; for s in ext.settings { if let v = s.fallback { defaults += "dbar.settings[\"\(s.key)\"] = \(TomlEdit.literal(v))\n" } }
            let feed = await show(defaults + code, permissions: ext.permissions, seconds: 15); #expect(feed != nil && feed?.color != "error", "\(ext.id): \(String(describing: feed))")
        }
    }
}
