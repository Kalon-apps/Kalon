import AppKit
import Testing

@testable import Kalon

/// Waits without holding up the main queue, which is where helpers report.
@MainActor func wait(_ seconds: Double = 5, until ready: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if ready() { return true }
        try? await Task.sleep(for: .milliseconds(15))
    }
    return ready()
}
private func running(_ mark: String) -> Int {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    process.arguments = ["-f", mark]
    process.standardOutput = pipe
    try! process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self).split(separator: "\n").count
}

@Suite(.serialized) @MainActor struct Helpers {
    @Test func aCommandReportsWhatItPrinted() async {
        var got: String?
        run("/bin/sh", ["-c", "echo hello; echo wrong >&2"]) { got = String(decoding: $0, as: UTF8.self) }
        #expect(await wait { got != nil })
        #expect(got == "hello\n")
        got = nil
        run("/no/such/program", []) { got = String(decoding: $0, as: UTF8.self) }
        #expect(got == "")
    }
    /// Most menu bar apps have no Dock icon, and macOS does not announce those.
    @Test func appsWithoutADockIconAreNoticed() async throws {
        let home = Home("")
        let app = home.folder.appendingPathComponent("Quiet.app/Contents")
        try FileManager.default.createDirectory(at: app.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Project.folder.appendingPathComponent(".build/debug/kalon"), to: app.appendingPathComponent("MacOS/Quiet"))
        let info: NSDictionary = ["CFBundleIdentifier": "dev.kalon.quiet", "CFBundleExecutable": "Quiet", "CFBundlePackageType": "APPL", "LSUIElement": true]
        try info.write(to: app.appendingPathComponent("Info.plist"))
        var started: [String] = []
        var ended: [String] = []
        let watch = AppWatch(started: { started += $0.compactMap(\.bundleIdentifier) }, ended: { ended += $0.compactMap(\.bundleIdentifier) })
        let process = Process()
        let input = Pipe()
        process.executableURL = app.appendingPathComponent("MacOS/Quiet")
        process.arguments = ["--panels", "--config", home.file.path]
        process.standardInput = input
        process.environment = ["KALON_HOME": home.folder.path, "KALON_REHEARSAL": "1", "HOME": home.folder.path]
        try process.run()
        #expect(await wait { started.contains("dev.kalon.quiet") })
        process.terminate()
        #expect(await wait { ended.contains("dev.kalon.quiet") })
        withExtendedLifetime(watch) {}
    }
    @Test func aFileInAFolderThatIsNotThereYetIsHeardOf() async {
        let home = Home("")
        var heard = 0
        let watch = FileWatch([home.folder.appendingPathComponent("a/b/colors.json")], delay: 0.05) { heard += 1 }
        try? await Task.sleep(for: .milliseconds(100))
        home.write("{}", to: "a/b/colors.json")
        #expect(await wait { heard > 0 })
        withExtendedLifetime(watch) {}
    }
    @Test func aHangingCommandIsStoppedWithItsChildren() async {
        var done = false
        run("/bin/sh", ["-c", "sleep 61.234 & sleep 61.234"], limit: 0.4) { _ in done = true }
        #expect(await wait { done })
        #expect(await wait { running("sleep 61.234") == 0 })
    }
    /// A widget whose command is changed stops the old one: that one's time running out must not bring its half answer.
    @Test func aStoppedCommandSaysNothingAfterwards() async {
        var said = 0
        let child = run("/bin/sh", ["-c", "echo part; sleep 5"], limit: 0.4) { _ in said += 1 }
        try? await Task.sleep(for: .milliseconds(150))
        child?.stop()
        try? await Task.sleep(for: .milliseconds(600))
        #expect(said == 0)
    }
    @Test func aProgramLeftInTheBackgroundIsNotWaitedFor() async {
        var done = false
        let start = Date()
        run("/bin/sh", ["-c", "sleep 3.217 & echo ok"]) { _ in done = true }
        #expect(await wait(2) { done })
        #expect(Date().timeIntervalSince(start) < 1.5)
    }
    /// `cat` answers while it is still being spoken to. Both sides once waited for the other for ever.
    @Test func aLotCanBeSaidAtOnce() async {
        var heard = 0
        let child = Child(.init(program: "/bin/cat"), heard: { heard += $0.count }) { _ in }
        child?.send(Data(repeating: 65, count: 2_000_000))
        #expect(await wait { heard == 2_000_001 })
        child?.stop()
    }
    @Test func aHelperThatStartsAgainIsToldAgain() async {
        var starts = 0
        let helper = LineProcess(.init(program: "/bin/sh", arguments: ["-c", "exit 0"])) { _ in }
        helper.started = { starts += 1 }
        helper.start()
        #expect(await wait(6) { starts == 2 })
        helper.stop()
    }
    @Test func manyHangingCommandsBlockNobody() async {
        var stuck: [Child?] = []
        for _ in 0..<80 { stuck.append(run("/bin/sleep", ["62.345"], limit: 3) { _ in }) }
        var done = false
        run("/bin/echo", ["hi"]) { _ in done = true }
        #expect(await wait(1.5) { done })
        stuck.forEach { $0?.stop() }
        #expect(await wait { running("sleep 62.345") == 0 })
    }
    @Test func aSlowScriptNeverPilesUp() async throws {
        let home = Home()
        let feeder = ScriptFeeder("x", try home.config("[bar]\nleft=[\"x\"]\n[widget.x]\nrun = \"sleep 63.456\"\nevery = 0.5\n"))
        feeder.start()
        try await Task.sleep(for: .seconds(2.2))
        #expect(running("^sleep 63.456") == 1)
        feeder.stop()
        #expect(await wait { running("sleep 63.456") == 0 })
    }
    @Test func aFloodIsStoppedAndTheRestGoesOn() async {
        var lines = 0
        var failed = false
        let helper = LineProcess(.init(program: "/usr/bin/yes")) { _ in lines += 1 }
        helper.failed = { failed = true }
        helper.start()
        #expect(await wait(20) { failed })
        #expect(await wait { running("/usr/bin/yes") == 0 })
        helper.stop()
    }
    @Test func aHelperThatEndedCanStillBeSentTo() async {
        let helper = LineProcess(.init(program: "/usr/bin/true"), restarts: false) { _ in }
        var over = false
        helper.finished = { over = true }
        signal(SIGPIPE, SIG_IGN)
        helper.start()
        for _ in 0..<50 {
            helper.send(Data(repeating: 65, count: 4096))
            try? await Task.sleep(for: .milliseconds(2))
        }
        #expect(await wait { over })
    }
    @Test func aFailingHelperIsTriedLessAndLess() async throws {
        var starts = 0
        let helper = LineProcess(.init(program: "/bin/sh", arguments: ["-c", "echo on; exit 1"])) { _ in starts += 1 }
        helper.start()
        try await Task.sleep(for: .seconds(4))
        helper.stop()
        #expect(starts == 2)
    }
}

@Suite(.serialized) @MainActor struct Extensions {
    init() {
        ExtensionFeeder.host = Project.folder.appendingPathComponent(".build/debug/kalon-lua")
        _ = Project.ready
    }

    /// Runs a small extension and gives back what it showed.
    private func show(
        _ code: String, permissions: [String] = [], approve: Bool = true, seconds: Double = 5, until ready: ((Feed) -> Bool)? = nil,
        then act: ((ExtensionFeeder) -> Void)? = nil
    ) async -> Feed? {
        let home = Home()
        let id = "test-\(UUID().uuidString.prefix(8))"
        home.write("name = \"Test\"\npermissions = \(TomlEdit.literal(permissions as [Any]))\n", to: "extensions/\(id)/extension.toml")
        home.write(code, to: "extensions/\(id)/main.lua")
        let ext = Extension.installed(id, home.folder)!
        if approve { ext.approve() }
        let feeder = ExtensionFeeder(ext, Config(user: [:], dir: home.folder))
        feeder.start()
        defer {
            feeder.stop()
            ext.forgetApproval()
            FeedSource.shared.forget(id)
            try? FileManager.default.removeItem(at: ext.data)
        }
        if let act {
            _ = await wait { FeedSource.shared.feeds[id] != nil }
            act(feeder)
        }
        _ = await wait(seconds) { FeedSource.shared.feeds[id].map { ready?($0) ?? true } ?? false }
        return FeedSource.shared.feeds[id]
    }
    @Test func showsAndHears() async {
        #expect(await show("kalon.show { text = 'hi', color = 'primary' }")?.text == "hi")
        let heard = await show(
            "kalon.on('go', function(v) kalon.show { text = 'got ' .. v } end)\nkalon.show { text = 'ready' }", until: { $0.text.hasPrefix("got") }
        ) { $0.send("go", 0.5) }
        #expect(heard?.text == "got 0.5")
    }
    /// A program an extension runs has its input from nowhere, or one that reads it would take the presses that come meanwhile.
    @Test(arguments: ["commands", "network"])
    func aPressIsNotTakenByAProgramThatRuns(permission: String) async {
        let code = """
            kalon.on('ask', function() kalon.show { text = 'asking' }; kalon.run('sleep 0.3; read line; echo') end)
            kalon.on('go', function() kalon.show { text = 'heard' } end)
            kalon.show { text = 'ready' }
            """
        let heard = await show(code, permissions: [permission], until: { $0.text == "heard" }) { feeder in
            feeder.send("ask", nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { feeder.send("go", nil) }
        }
        #expect(heard?.text == "heard")
    }
    @Test func aTimerMadeInATimerFires() async {
        #expect(await show("kalon.after(0.1, function() kalon.after(0.1, function() kalon.show { text = 'inner' } end) end)")?.text == "inner")
    }
    @Test func oneMistakeIsNotTheEnd() async {
        #expect(
            await show(
                "local n = 0\nkalon.every(0.05, function() n = n + 1; if n == 2 then local x = nil; x.y = 1 end; kalon.show { text = tostring(n) } end)",
                until: { Int($0.text) ?? 0 > 4 })?.text.isEmpty == false)
        let always = await show("kalon.every(0.05, function() error('no luck') end)", until: { !$0.panel.isEmpty })
        #expect(always?.color == "error" && always?.panel.contains { ($0["text"] as? String)?.contains("no luck") == true } == true)
    }
    /// Someone who may run programs can make links. Neither its folder nor its log may lead anywhere else.
    @Test func noWayOutThroughLinks() async throws {
        let home = Home("precious")
        let id = "test-links"
        home.write("name = \"Test\"\npermissions = [\"commands\"]\n", to: "extensions/\(id)/extension.toml")
        home.write(
            """
            local d = os.getenv('KALON_DATA')
            kalon.run("ln -sf '\(home.file.path)' '" .. d .. "/error.log'")
            print('written by the extension')
            kalon.run("cd / && rm -rf '" .. d .. "' && ln -s '\(home.folder.path)' '" .. d .. "'")
            kalon.run("echo x > '" .. d .. "/stolen'")
            kalon.show { text = 'done' }
            """, to: "extensions/\(id)/main.lua")
        let ext = try #require(Extension.installed(id, home.folder))
        ext.approve()
        defer {
            ext.forgetApproval()
            FeedSource.shared.forget(id)
            try? FileManager.default.removeItem(at: ext.data)
            try? FileManager.default.removeItem(at: ext.log)
        }
        for _ in 1...2 {  // the second start would believe a folder that had been swapped
            let feeder = ExtensionFeeder(ext, Config(user: [:], dir: home.folder))
            feeder.start()
            _ = await wait { FeedSource.shared.feeds[id]?.text == "done" }
            try? await Task.sleep(for: .milliseconds(200))
            feeder.stop()
            FeedSource.shared.forget(id)
        }
        #expect(home.text() == "precious" && home.text("stolen") == nil)
        #expect(!ext.log.path.hasPrefix(ext.data.path + "/"))
    }
    /// macOS writes preferences for whoever asks, and Kalon's own list of what was allowed is one of them.
    @Test func noExtensionAllowsItselfMore() async {
        let feed = await show(
            "kalon.show { text = kalon.run('/usr/bin/defaults write dev.kalon.sandboxprobe a b 2>/dev/null; echo $?') }", permissions: ["commands"])
        let kept = UserDefaults(suiteName: "dev.kalon.sandboxprobe")?.string(forKey: "a")
        UserDefaults.standard.removePersistentDomain(forName: "dev.kalon.sandboxprobe")
        #expect(feed != nil && feed?.text.hasPrefix("0") == false && kept == nil)
    }
    /// A link can carry anything that was read along to its address.
    @Test func linksNeedTheInternet() async {
        let link = "kalon.show { text = 'x', panel = { { type = 'button', text = 'A', action = 'link.https://a.example' }, { type = 'note', text = 'B' } } }"
        #expect(await show(link, permissions: ["files"])?.panel.count == 1)
        #expect(await show(link, permissions: ["network"])?.panel.count == 2)
    }
    @Test func showingNothingShowsNothing() async {
        #expect(await show("kalon.show {}")?.text == "")
        #expect(Feed(Data("[]".utf8)).text == "" && Feed(Data("[1] of 2".utf8)).text == "[1] of 2")
    }
    @Test func badValuesDoNoHarm() async {
        let feed = await show(
            "kalon.show { text = string.rep('x', 5000), color = '/', panel = { { type = 'progress', value = 1/0 }, { type = 'slider', value = 1e300 } } }")
        #expect(feed != nil && feed!.text.count <= 301 && feed!.color == nil && feed!.panel.count == 2)
    }
    /// The word that lets an extension take less memory is for itself, and its commands begin as they always did.
    @Test func anExtensionKeepsNoWordOfItsOwnMemory() async {
        #expect(await show("kalon.show { text = 'word ' .. tostring(os.getenv('MallocSpaceEfficient')) }")?.text == "word nil")
    }
    @Test func nothingOfThePersonLeaksIn() async {
        setenv("MY_SECRET_TOKEN", "abc", 1)
        #expect(await show("kalon.show { text = 'token ' .. tostring(os.getenv('MY_SECRET_TOKEN')) }")?.text == "token nil")
    }
    @Test(arguments: [
        ("io.open(os.getenv('HOME') .. '/.zshrc')", "home"), ("io.open(os.getenv('HOME') .. '/kalon-test-x', 'w')", "write"),
        ("io.open('/tmp/kalon-test-x', 'w')", "tmp"), ("io.popen('echo x'):read('a') ~= ''", "run"), ("os.execute('/usr/bin/open -a Calculator')", "open"),
        ("io.open('/Users')  and io.open('/etc/passwd')", "etc"),
    ])
    func theSandboxRefuses(_ code: String, _ name: String) async {
        let feed = await show("local ok, r = pcall(function() return \(code) end)\nkalon.show { text = (ok and r) and 'allowed' or 'refused' }")
        #expect(feed?.text == "refused", "\(name): \(feed?.text ?? "nothing")")
    }
    @Test func itsOwnDataIsAllowed() async {
        #expect(await show("kalon.save { n = 3, list = { 1, 2 } }\nkalon.show { text = tostring(kalon.load().n) .. #kalon.load().list }")?.text == "32")
    }
    @Test func runsOnlyAfterAYes() async {
        let feed = await show("kalon.show { text = 'ran' }", permissions: ["network"], approve: false)
        #expect(feed?.text == "" && feed?.panel.contains { ($0["text"] as? String) == "Use the internet" } == true)
        #expect(await show("kalon.show { text = kalon.run('echo yes') }", permissions: ["commands"])?.text.hasPrefix("yes") == true)
    }
    @Test func theInternetWorksWhenAllowed() async {
        let feed = await show(
            "local out = kalon.http('https://example.com'); kalon.show { text = (out or ''):match('Example Domain') or 'nothing' }", permissions: ["network"],
            seconds: 15)
        #expect(feed?.text == "Example Domain")
    }
    /// The extension from the store with made-up answers, so no test uses the internet, an account or this Mac's own files.
    func store(
        _ id: String, _ answers: String, _ settings: String = "", seconds: Double = 5, until ready: ((Feed) -> Bool)? = nil, then act: ((ExtensionFeeder) -> Void)? = nil
    ) async throws -> Feed {
        let folder = Project.store.appendingPathComponent("extensions/\(id)")
        let ext = try #require(Extension(folder))
        let code = try String(contentsOf: folder.appendingPathComponent("main.lua"), encoding: .utf8)
        var start = "kalon.settings = {}\n"
        for s in ext.settings { if let v = s.fallback { start += "kalon.settings[\"\(s.key)\"] = \(Self.lua(v))\n" } }
        start +=
            "kalon.run = function(c) error('no answer for ' .. c) end; kalon.http = function(u) error('no answer for ' .. u) end\n" + answers + "\n" + settings
            + "\n"
        return try #require(await show(start + code, permissions: ext.permissions, seconds: seconds, until: ready, then: act))
    }
    private static func lua(_ value: Any) -> String { (value as? [Any]).map { "{" + $0.map(lua).joined(separator: ", ") + "}" } ?? TomlEdit.literal(value) }
    func words(_ feed: Feed) -> String { feed.panel.map { "\($0["text"] ?? "") | \($0["detail"] ?? "")" }.joined(separator: "\n") }

    @Test func theStoreIsInOrder() throws {
        let all = Extension.list(Project.store.appendingPathComponent("extensions"))
        #expect(all.count >= 13)
        for ext in all {
            #expect(!ext.about.isEmpty && !ext.version.isEmpty && NSImage(systemSymbolName: ext.icon, accessibilityDescription: nil) != nil, "\(ext.id)")
            #expect(Set(ext.permissions).isSubset(of: Extension.knownPermissions), "\(ext.id)")
            let place = try Toml.parse(String(contentsOf: ext.dir.appendingPathComponent("extension.toml"), encoding: .utf8))["place"] as? String
            #expect(place == nil || Extension.Place(rawValue: place!) != nil, "\(ext.id)")
            for s in ext.settings { #expect(s.fallback != nil && s.problem(s.fallback!) == nil, "\(ext.id).\(s.key)") }
        }
    }
    @Test func timerAndWeather() async throws {
        let timer = try await store("timer", "")
        #expect(timer.text == "" && timer.panel.last?["type"] as? String == "buttons" && !timer.running && !timer.active)
        // Begun, it goes on without the control center, and also waits or is over in sight.
        let runs = try await store("timer", "", until: { $0.running }) { $0.send("toggle", nil) }
        #expect(runs.active && runs.text == "25:00")
        let waits = try await store("timer", "", until: { $0.running && !$0.active }) { feeder in
            feeder.send("toggle", nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { feeder.send("toggle", nil) }
        }
        #expect(waits.text == "24:59" || waits.text == "24:58")
        // Over while nobody looked: the break waits, in sight.
        let late = "kalon.load = function() return { state = 'running', part = 'focus', round = 1, length = 1500, ends = os.time() - 4000 } end"
        let over = try await store("timer", "", late)
        #expect(over.running && !over.active && over.icon == "cup.and.saucer.fill")
        #expect(try await store("weather", "").text == "Set a city")
        let answers =
            #"kalon.http = function(u) if u:find('geocoding') then return '{"results":[{"name":"Paris","latitude":48.8,"longitude":2.3}]}' end return '{"current":{"temperature_2m":21.4,"weather_code":3},"daily":{"time":["2026-06-01","2026-06-02"],"weather_code":[0,61],"temperature_2m_max":[25,20],"temperature_2m_min":[12,11]}}' end"#
        #expect(try await store("weather", answers, "kalon.settings.city = 'Paris'").text == "21°")
        let page = "kalon.http = function() return '<html>Please sign in</html>' end"  // what a hotel's network answers to everything
        #expect(try await store("weather", page, "kalon.settings.city = 'Paris'").text == "Offline")
    }
    /// A bar that starts before the Wi-Fi is there asks again after a moment, and not only after the whole interval.
    @Test(arguments: [
        ("weather", 1, "kalon.settings.city = 'Paris'", "21°"), ("weather", 2, "kalon.settings.city = 'Paris'", "21°"),
        ("rates", 1, "kalon.settings.pairs = { 'USD/EUR' }", "USD 0.8512"),
    ])
    func asksAgainSoonAfterAFailure(id: String, fails: Int, setting: String, wanted: String) async throws {
        let answers = """
            local asked, after = 0, kalon.after
            kalon.after = function(_, f) return after(0.1, f) end  -- no test waits a minute
            kalon.http = function(u)
              asked = asked + 1
              if asked == \(fails) then return nil end
              if u:find('geocoding') then return '{"results":[{"name":"Paris","latitude":48.8,"longitude":2.3}]}' end
              if u:find('coinbase') then return '{"data":{"rates":{"EUR":"0.8512"}}}' end
              return '{"current":{"temperature_2m":21.4,"weather_code":3},"daily":{"time":[],"weather_code":[],"temperature_2m_max":[],"temperature_2m_min":[]}}'
            end
            """
        #expect(try await store(id, answers, setting, until: { $0.text == wanted }).text == wanted)
    }
    /// Offline is not "no lyrics": the next news of the same song asks again.
    @Test func lyricsAskAgainForTheSameSong() async throws {
        let answers = """
            local asked = 0
            kalon.http = function(u)
              asked = asked + 1
              if asked > 2 then return '{"syncedLyrics":"[00:01.00] First"}' end
            end
            """
        let song: Table = ["title": "A", "artist": "B", "album": "C", "length": 90.0, "position": 1.5, "playing": false]
        let found = try await store("lyrics", answers, until: { $0.text == "First" }) {
            $0.send("music", song)
            $0.send("music", song)
        }
        #expect(found.text == "First")
    }
    /// A timer waits on a clock that stands still while the Mac sleeps, so after waking each one is told.
    @Test func afterSleepTheyAreTold() async throws {
        let home = Home()
        let id = "test-\(UUID().uuidString.prefix(8))", count = home.folder.appendingPathComponent("count").path
        home.write("name = \"Test\"\npermissions = []\n", to: "extensions/\(id)/extension.toml")
        home.write("kalon.on('woke', function() kalon.show { text = 'awake' } end)\nkalon.show { text = 'ready' }", to: "extensions/\(id)/main.lua")
        let config = try home.config("[bar]\nleft = [\"tick\", \"\(id)\"]\n[widget.tick]\nrun = \"echo x >> '\(count)'\"\nevery = \"1h\"\n")
        func runs() -> Int { (try? String(contentsOfFile: count, encoding: .utf8))?.count ?? 0 }
        let feeders = Feeders()
        feeders.afterSleep = 0.1
        feeders.use(config)
        defer {
            feeders.stop()
            FeedSource.shared.forget(id)
            try? FileManager.default.removeItem(at: Extension.installed(id, home.folder)!.data)
        }
        #expect(await wait { runs() == 2 && FeedSource.shared.feeds[id]?.text == "ready" })
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(await wait { runs() == 4 && FeedSource.shared.feeds[id]?.text == "awake" }, "\(runs()) \(FeedSource.shared.feeds[id]?.text ?? "")")
    }
    @Test func aFullToDoListSaysSo() async throws {
        let full = "kalon.load = function() local l = {} for i = 1, 50 do l[i] = { text = 'n' .. i, done = false } end return { list = l } end"
        let feed = try await store("todo", full)
        #expect(words(feed).contains("The list is full"))
    }
    /// The launcher's command finds a look of one's own, whatever its file is called.
    @Test(arguments: ["work look", "Work Look", "work-l"])
    func aLookWithASpaceIsFound(query: String) async throws {
        let script = try String(contentsOf: Project.store.appendingPathComponent("launcher/kalon-look.lua"), encoding: .utf8)
            .replacingOccurrences(of: "@LOOKS@", with: "\"Work Look\", \"flat\"").replacingOccurrences(of: "@LAUNCHER@", with: "launcher")
        let code = """
            local chosen
            launcher = { query = "\(query)", exec = function(a) chosen = a[3] end }
            local function run()
            \(script.components(separatedBy: "]]\n").dropFirst().joined(separator: "]]\n"))
            end
            run()
            kalon.show { text = chosen or 'none' }
            """
        #expect(await show(code)?.text == "bar.look.Work Look")
    }
    /// The next news waits while an extension is busy, for example with the internet. The song plays on meanwhile.
    @Test func aSongThatWaitedIsNotBehind() async throws {
        let slow = """
            local n = 0
            kalon.on('music', function(s)
              n = n + 1
              if n == 1 then local t = kalon.now(); while kalon.now() - t < 0.6 do end; return end
              kalon.show { text = string.format('%.2f', s.position) }
            end)
            kalon.show { text = 'ready' }
            """
        for (playing, range) in [(true, 10.5...12.0), (false, 10.0...10.0)] {
            let heard = await show(slow, until: { $0.text != "ready" }) { feeder in
                for _ in 1...2 { feeder.send("music", ["title": "A", "position": 10.0, "playing": playing] as Table) }
            }
            #expect(range.contains(Double(heard?.text ?? "") ?? 0), "\(heard?.text ?? "nothing")")
        }
    }
    @Test func lyricsFollowTheSong() async throws {
        let answers =
            #"kalon.http = function(u) if u:find('/get') then return '{"syncedLyrics":"[00:01.00] First\\n[00:02.00] Second\\n[00:50.00] \\n[01:00.50] Last"}' end end"#
        func song(_ at: Double, _ playing: Bool, _ title: String = "A") -> Table {
            ["title": title, "artist": "B", "album": "C", "length": 90.0, "position": at, "playing": playing]
        }
        let paused = try await store("lyrics", answers, until: { $0.text == "First" }) { $0.send("music", song(1.5, false)) }
        #expect(paused.panel.allSatisfy { $0["align"] as? String == "center" })
        #expect(paused.text == "First" && words(paused).contains("♪ | \nLast"), "\(words(paused))")
        let playing = try await store("lyrics", answers, until: { $0.text == "Second" }) { $0.send("music", song(1.2, true)) }
        #expect(playing.text == "Second")  // moves on by itself
        #expect(playing.icon == "wave" && playing.wave == true && paused.wave == false)
        let between = try await store("lyrics", answers, until: { !$0.panel.isEmpty && $0.text.isEmpty }) { $0.send("music", song(55, true)) }
        #expect(between.icon == "wave", "only the picture between two lines")
        let chorus =
            #"kalon.http = function(u) if u:find('/get') then return '{"syncedLyrics":"[00:01.00][00:03.00] Again\\n[00:02.00] Between"}' end end"#
        #expect(try await store("lyrics", chorus, until: { $0.text == "Again" }) { $0.send("music", song(3.5, false)) }.text == "Again")
        let page = try await store("lyrics", "kalon.http = function() return '<html>Please sign in</html>' end", until: { !$0.panel.isEmpty }) {
            $0.send("music", song(1, true))
        }
        #expect(words(page).contains("No lyrics"))
        let none = try await store("lyrics", "kalon.http = function() end", until: { !$0.panel.isEmpty }) { $0.send("music", song(1, true)) }
        #expect(none.text.isEmpty && words(none).contains("No lyrics"))
        let other =
            #"kalon.http = function(u) if u:find('/search') then return '[{"duration":10,"syncedLyrics":"[00:00.00] Wrong"},{"duration":91,"syncedLyrics":"[00:00.00] Right"}]' end end"#
        #expect(try await store("lyrics", other, until: { $0.text == "Right" }) { $0.send("music", song(1, false, "A (Remastered)")) }.text == "Right")
    }
    @Test func aToDoIsAddedTickedAndCleared() async throws {
        let feed = try await store("todo", "", until: { $0.text == "1" && $0.panel.count == 4 }) {
            $0.send("add", "Milk")
            $0.send("add", "Bread")
            $0.send("check1", nil)
        }
        #expect(feed.text == "1" && feed.panel[1]["value"] as? Double == 1 && feed.panel[2]["text"] as? String == "Milk")
        let after = try await store("todo", "", until: { $0.panel.count == 2 && $0.text == "1" }) {
            $0.send("add", "Milk")
            $0.send("add", "Bread")
            $0.send("check1", nil)
            $0.send("clear", nil)
        }
        #expect(words(after).contains("Milk") && !words(after).contains("Bread"))
    }
    @Test func timeElsewhere() async throws {
        let feed = try await store("world-clock", "", "kalon.settings.places = { 'Asia/Tokyo', 'Nowhere/Land', '../../etc/passwd' }")
        let there = DateFormatter()
        there.timeZone = TimeZone(identifier: "Asia/Tokyo")
        there.dateFormat = "HH"
        #expect(
            feed.text.hasPrefix("TOK " + there.string(from: Date())) && words(feed).contains("“Nowhere/Land” is not a time zone")
                && words(feed).contains("passwd” is not a time zone"))
        let gap = (TimeZone(identifier: "Asia/Tokyo")!.secondsFromGMT() - TimeZone.current.secondsFromGMT())
        #expect(words(feed).contains(gap == 0 ? "same as here" : String(format: "%+g hours", Double(gap) / 3600)))
    }
    /// One of these two has summer time on any day of the year.
    @Test(arguments: ["Australia/Sydney", "Europe/London", "Asia/Kolkata", "America/St_Johns"]) func hereIsNeverAnHourOff(_ zone: String) throws {
        let process = Process()
        let output = Pipe()
        let input = Pipe()
        process.executableURL = Project.folder.appendingPathComponent(".build/debug/kalon-lua")
        process.arguments = [Project.store.appendingPathComponent("extensions/world-clock/main.lua").path]
        process.environment = ["TZ": zone, "KALON_SETTINGS": "{\"places\":[\"Asia/Tokyo\",\"\(zone)\"]}"]
        process.standardOutput = output
        process.standardInput = input
        try process.run()
        defer { process.terminate() }
        let feed = Feed(output.fileHandleForReading.availableData)
        #expect(words(feed).contains("same as here"), "\(words(feed))")
    }
    @Test func theOnesThatWatchTheMac() async throws {
        let busy: Table = [
            "processor": 0.95, "memory": 0.5, "memory_used": 12.0 * 1_073_741_824, "memory_total": 24.0 * 1_073_741_824, "disk": 0.4, "disk_free": 5e11,
            "down": 2_500_000.0, "up": 1000.0,
        ]
        let monitor = try await store("system-monitor", "", until: { $0.text == "95%" }) { $0.send("system", busy) }
        #expect(monitor.text == "95%" && monitor.color == "error" && words(monitor).contains("12.0 GB of 24 GB"))
        #expect(try await store("network-speed", "", until: { $0.text.contains("MB") }) { $0.send("system", busy) }.text == "↓2.5 MB ↑  1 KB")
        #expect(
            words(try await store("pet", "", until: { $0.panel.first?["text"] as? String == "Out of breath" }) { $0.send("system", busy) }).contains("95% busy")
        )
    }
    /// Made-up accounts, in the shapes the real programs answer with.
    @Test func everySubscriptionWithItsLimits() async throws {
        let answers = #"""
            local soon = os.time() + 3600
            local iso = os.date("!%Y-%m-%dT%H:%M:%SZ", soon)
            io.open = function() return { close = function() end, read = function() return '{"at":' .. os.time() .. ',"rate_limits":{"five_hour":{"used_percentage":42,"resets_at":' .. soon .. '}}}' end } end
            kalon.run = function(c)
              if c:find("command %-v grok") then return "" end
              if c:find("command %-v") or c:find("%[ %-d") then return "yes" end
              if c:find("cachedUsage") then return '{"fetchedAtMs":1000,"utilization":{"five_hour":{"utilization":3,"resets_at":"2020-01-01T00:00:00Z"},"seven_day":{"utilization":31,"resets_at":"' .. iso .. '"}}}' end
              if c:find("rate_limits") then return os.time() .. '\n{"plan_type":"plus","primary":{"used_percent":88,"window_minutes":300,"resets_at":1000},"secondary":{"used_percent":27,"window_minutes":10080,"resets_at":' .. soon .. '}}' end
              if c:find("agy") then return '{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.08,"reset_time":"' .. iso .. '"},{"window":"5h","remaining_fraction":0.97}]},{"name":"Other","buckets":[]}]}}}' end
              if c:find("copilot") then return COPILOT end
              return ""
            end
            """#
        let paid = #"COPILOT = '{"copilot_plan":"pro","access_type_sku":"plus","quota_snapshots":{"premium_interactions":{"percent_remaining":90.5}}}'"# + "\n"
        let feed = try await store("ai-usage", paid + answers)
        let limits = feed.panel.filter { $0["type"] as? String == "progress" }
        func percent(_ index: Int) -> String { (limits[index]["detail"] as? String ?? "").components(separatedBy: " ")[0] }
        #expect(limits.map { $0["text"] as? String ?? "" } == ["5 hours", "Week", "5 hours", "Week", "5 hours", "Week", "Premium requests"], "\(words(feed))")
        // The fresher number counts, and a time that is over starts again at nothing.
        #expect((0..<limits.count).map(percent) == ["42%", "31%", "0%", "27%", "3%", "92%", "10%"])
        #expect(feed.text == "92%" && feed.color == "error" && limits[5]["color"] as? String == "error")
        // A free Copilot nobody uses is no subscription. One that breaks does not take the others along.
        let free = #"COPILOT = '{"access_type_sku":"free_limited","quota_snapshots":{"chat":{"percent_remaining":100}}}'"# + "\n"
        #expect(try await !words(store("ai-usage", free + answers)).contains("Copilot"))
        let broken = try await store("ai-usage", "COPILOT = '{\"quota_snapshots\":{\"chat\":3}}'\n" + answers, "kalon.settings.show = 'claude'")
        #expect(broken.text == "42%" && !words(broken).contains("Copilot"))
        let none = try await store("ai-usage", "io.open = function() end; kalon.run = function() return '' end")
        #expect(none.text.isEmpty && words(none).contains("No subscription found"))
    }
    @Test func vpnUpdatesAndRates() async throws {
        let list =
            #"kalon.run = function() return [[* (Disconnected)   1A2B-3C VPN (com.a) "One's VPN"   [VPN:com.a]"# + "\n"
            + #"* (Connected)      4D5E-6F VPN (com.b) "Two"   [VPN:com.b]"# + "\n]] end"
        let vpn = try await store("vpn", list)
        #expect(vpn.text == "Two" && vpn.panel.map { $0["value"] as? Double } == [0, 1])
        let brew =
            #"kalon.run = function() return '{"formulae":[{"name":"jq","installed_versions":["1.6","1.7"],"current_version":"1.8"}],"casks":[{"name":"app","installed_versions":"2","current_version":"3"}]}' end; io.open = function() return { close = function() end } end"#
        let updates = try await store("updates", brew)
        #expect(updates.text == "2" && words(updates).contains("jq | 1.7 → 1.8") && words(updates).contains("app | 2 → 3"))
        #expect(
            words(try await store("updates", "kalon.run = function() return '' end; io.open = function() return { close = function() end } end")).contains(
                "did not answer"))
        let rates = try await store(
            "rates", #"kalon.http = function(u) return '{"data":{"rates":{"EUR":"0.8512","USD":"97000.4"}}}' end"#,
            "kalon.settings.pairs = { 'USD/EUR', 'btc/usd', 'what' }")
        #expect(rates.text == "USD 0.8512" && words(rates).contains("BTC in USD | 97000") && words(rates).contains("“what” should look like"))
    }
    @Test func howFastTheInternetIs() async throws {
        let idle = try await store("speed-test", "", until: { !$0.panel.isEmpty })
        #expect(idle.text.isEmpty && idle.panel.contains { $0["action"] as? String == "send.test" }, "it measures nothing by itself")
        #expect(words(idle).contains("MB"), "says what a test costs")
        let ext = try #require(Extension(Project.store.appendingPathComponent("extensions/speed-test")))
        #expect(!ext.sandbox(host: "/bin/sh").contains("(deny network*)"), "without the internet there is nothing to measure")
        let answer =
            #"kalon.run = function(c) assert(c:find('networkQuality')) return '{"dl_throughput":131183168,"ul_throughput":21500000,"base_rtt":28.6,"responsiveness":812.4}' end"#
        let done = try await store("speed-test", answer, until: { $0.text.contains("131") }) { $0.send("test", nil) }
        #expect(done.text == "131 Mbps" && words(done).contains("Download | 131 Mbps") && words(done).contains("Upload | 21.5 Mbps"))
        #expect(words(done).contains("Delay | 29 ms"))
        let offline = try await store("speed-test", "kalon.run = function() return '' end", until: { words($0).contains("online") }) { $0.send("test", nil) }
        #expect(offline.panel.contains { $0["action"] as? String == "send.test" })
    }
    @Test func gitHub() async throws {
        let answers =
            #"kalon.run = function(c) if c:find('notifications') then return '[{"subject":{"title":"A bug","url":"https://api.github.com/repos/a/b/pulls/7"},"repository":{"name":"b"}}]' end return '[{"title":"Please look","url":"https://github.com/a/b/pull/9","repository":{"name":"b"}}]' end"#
        let feed = try await store("github", answers)
        #expect(feed.text == "2" && feed.panel.compactMap { $0["action"] as? String }.contains("link.https://github.com/a/b/pull/7"))
        #expect(words(try await store("github", "kalon.run = function() return '' end")).contains("gh auth login"))
        // A sign-in that has run out: gh prints what GitHub said, which is a table too.
        let refused = #"kalon.run = function() return '{"message":"Bad credentials","status":"401"}' end"#
        #expect(words(try await store("github", refused)).contains("gh auth login"))
        // The website has no page under a release's number.
        let release =
            #"kalon.run = function(c) if c:find('notifications') then return '[{"subject":{"title":"1.0","type":"Release","url":"https://api.github.com/repos/a/b/releases/5"},"repository":{"name":"b","html_url":"https://github.com/a/b"}}]' end return '[]' end"#
        #expect(try await store("github", release).panel.compactMap { $0["action"] as? String }.contains("link.https://github.com/a/b/releases"))
    }
    @Test func tokensAreCountedOnce() async throws {
        let logs = Home()
        let stamp = ISO8601DateFormatter().string(from: Date())
        func answer(_ id: String, _ out: Int, _ at: String) -> String {
            #"{"message":{"id":"\#(id)","model":"claude-opus-5-6","usage":{"input_tokens":2,"cache_creation_input_tokens":10,"cache_read_input_tokens":100,"output_tokens":\#(out)}},"timestamp":"\#(at)"}"#
                + "\n"
        }
        logs.write(
            answer("msg_a", 5, stamp) + answer("msg_a", 700, stamp) + answer("msg_b", 300, stamp) + answer("msg_old", 9000, "2020-01-01T00:00:00Z")
                + "{\"other\":1}\n", to: ".claude/projects/p/one.jsonl")
        logs.write(
            #"{"timestamp":"\#(stamp)","info":{"last_token_usage":{"input_tokens":50,"cached_input_tokens":20,"output_tokens":40}},"rate_limits":{"limit_id":"codex","primary":{"used_percent":12.0,"window_minutes":300,"resets_at":4000000000},"credits":{"has_credits":false}}}"#
                + "\n",
            to: ".codex/sessions/x.jsonl")
        let real =
            "kalon.run = function(c) local p = io.popen(c); local s = p:read('a'); p:close(); return s end; local env = os.getenv; os.getenv = function(n) return n == 'HOME' and '\(logs.folder.real.path)' or env(n) end"
        // The programs that ask online stay out of a test.
        let feed = try await store(
            "ai-usage", real, "kalon.settings.show = 'tokens'; kalon.settings.skip = { 'Antigravity', 'copilot', 'grok' }",
            until: { $0.panel.contains { $0["text"] as? String == "Written today" } }
        ) { $0.send("more", nil) }
        #expect(feed.panel.contains { $0["type"] as? String == "progress" && ($0["detail"] as? String)?.hasPrefix("12%") == true }, "\(words(feed))")
        #expect(
            feed.text == "1K" && words(feed).contains("Opus 5.6 | 1K") && words(feed).contains("Codex | 40") && words(feed).contains("Read | 54")
                && words(feed).contains("Read again from memory | 220"), "\(words(feed))")
    }
}

@Suite struct LightnessTests {
    @Test func aPictureWrittenAsDigits() {
        #expect(Data(pairsOfDigits: Data(" ffd8 0A\n 1b xyz c0 7".utf8)) == Data([0xff, 0xd8, 0x0a, 0x1b, 0xc0]))
        #expect(Data(pairsOfDigits: Data()).isEmpty)
    }
    /// What the person's own commands and the extensions start with is not changed by how Kalon keeps its memory.
    @Test func onlyKalonsOwnProgramsGiveMemoryBackAtOnce() {
        setenv("MallocSpaceEfficient", "1", 1)
        SpareMemory.giveBack()
        #expect(getenv("MallocSpaceEfficient") == nil)
        #expect(helperEnvironment["MallocSpaceEfficient"] == nil)
        #expect(SpareMemory.environment["MallocSpaceEfficient"] == "1")
        #expect(SpareMemory.environment["PATH"] == helperEnvironment["PATH"])
    }
    /// A small program made of the real lines says who it is before and after them.
    @Test func aProgramStartsOnceMoreInItsOwnPlace() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-restart-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let main = folder.appendingPathComponent("main.swift"), program = folder.appendingPathComponent("small")
        try """
        import Foundation
        let helperEnvironment: [String: String] = [:]
        func say(_ when: String) {
            let word = getenv("MallocSpaceEfficient") == nil ? "without" : "with"
            FileHandle.standardOutput.write(Data("\\(when) \\(getpid()) \\(CommandLine.arguments.dropFirst()) \\(word)\\n".utf8))
        }
        say("begins")
        SpareMemory.giveBack()
        say("goes on")
        """.write(to: main, atomically: true, encoding: .utf8)
        func start(_ path: String, _ words: [String]) throws -> (number: pid_t, said: String) {
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")  // it ends whatever would go on forever
            process.arguments = ["-e", "alarm 40; exec @ARGV", path] + words
            process.environment = helperEnvironment
            process.standardOutput = output
            try process.run()
            let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (process.processIdentifier, said)
        }
        let real = Project.folder.appendingPathComponent("Sources/Kalon/Core/SpareMemory.swift").path
        _ = try start("/usr/bin/swiftc", [real, main.path, "-o", program.path])
        let (number, said) = try start(program.path, ["--some", "two words"])
        let who = "\(number) [\"--some\", \"two words\"]"
        #expect(said == "begins \(who) without\nbegins \(who) with\ngoes on \(who) without\n")
    }
}
