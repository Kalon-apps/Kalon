import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// The store's Pomodoro extension (its folder is "timer"), with a clock that goes on only when the test says so.
extension Extensions {
    /// pass(s): time goes by and what is due runs. sleep(s): the Mac slept, and then what is overdue runs once.
    private static let fake = """
        local real_after, real_show = kalon.after, kalon.show
        T, WALL = 0, 1000000
        os.time = function() return math.floor(WALL + T) end
        kalon.now = function() return T end
        TIMERS, ON, SHOWN, SAID, SAVED, WOKE, OUT = {}, {}, nil, {}, nil, 0, {}
        kalon.after = function(s, f) local t = { at = T + s, f = f }; TIMERS[#TIMERS + 1] = t; return t end
        kalon.every = function() error("nothing is to run every so often") end
        kalon.cancel = function(t) t.off = true end
        kalon.on = function(n, f) ON[n] = f end
        kalon.show = function(t) SHOWN = t end
        kalon.notify = function(a, b) SAID[#SAID + 1] = a .. " " .. b end
        kalon.save = function(t) SAVED = kalon.json.decode(kalon.json.encode(t)) end
        kalon.load = function() return SAVED or {} end
        local function first()
          local best
          for _, t in ipairs(TIMERS) do if not t.off and (not best or t.at < best.at) then best = t end end
          return best
        end
        function pass(s)
          local till = T + s
          while true do
            local t = first()
            if not t or t.at > till + 1e-6 then break end
            T = math.max(T, t.at); t.off = true; WOKE = WOKE + 1; t.f()
          end
          T = till
        end
        function sleep(s)
          T = T + s
          local due = {}
          for _, t in ipairs(TIMERS) do if not t.off and t.at <= T then due[#due + 1] = t end end
          for _, t in ipairs(due) do t.off = true; t.f() end
        end
        function press(n, v) ON[n](v) end
        function waiting() local n = 0; for _, t in ipairs(TIMERS) do if not t.off then n = n + 1 end end; return n end
        function said() local all = table.concat(SAID, " + "); SAID = {}; return all end
        function look()
          local s, rows = SHOWN, {}
          for _, r in ipairs(s.panel or {}) do
            local line
            if r.type == "buttons" then
              local names = {}
              for _, i in ipairs(r.items) do names[#names + 1] = i.text end
              line = "[" .. table.concat(names, " ") .. "]"
            elseif r.type == "choice" then
              local names = {}
              for _, i in ipairs(r.items) do names[#names + 1] = i.text end
              line = r.text .. "=" .. r.value .. "(" .. table.concat(names, ",") .. ")"
            elseif r.type == "progress" then line = string.format("bar %.2f", r.value)
            else line = r.text .. (r.detail and " / " .. r.detail or "") end
            rows[#rows + 1] = line
          end
          return table.concat({ s.icon, s.color or "-", s.text == "" and "_" or s.text, s.active and "on" or "off", s.running and "busy" or "idle" }, " ")
            .. " :: " .. table.concat(rows, " ; ")
        end
        function note(s) OUT[#OUT + 1] = tostring(s) end
        real_after(0, function()
          local ok, why = pcall(SCENARIO)
          if not ok then note("ERROR " .. tostring(why)) end
          local rows = {}
          for _, x in ipairs(OUT) do rows[#rows + 1] = { type = "note", text = x } end
          real_show { text = "done", panel = rows }
        end)
        """
    /// What the scenario noted. `setup` is Lua that stands before the extension: settings, what was saved, the time of day.
    private func pomodoro(_ scenario: String, _ setup: String = "") async throws -> [String] {
        let feed = try await store(
            "timer", Self.fake, setup + "\nfunction SCENARIO()\n" + scenario + "\nend", seconds: 30, until: { $0.text == "done" })
        return feed.panel.compactMap { $0["text"] as? String }
    }
    private static let rest = "timer - _ off idle :: Minutes ; Focus=25(25,40,60) ; Break=5(5,10,15) ; [Start]"

    @Test func pomodoroAtRestAsksForTheTimes() async throws {
        let seen = try await pomodoro(
            """
            note(look()); note(waiting())
            local focus, rest = SHOWN.panel[2], SHOWN.panel[3]
            note(focus.action .. " " .. focus.other.min .. " " .. focus.other.max)
            note(rest.action .. " " .. rest.other.min .. " " .. rest.other.max)
            """)
        #expect(seen == [Self.rest, "0", "setting.minutes 1 180", "setting.break_minutes 1 60"])
    }
    /// "minutes" was the only setting before, and whoever set it finds it as their focus time.
    @Test func pomodoroKeepsTheOldSetting() async throws {
        let seen = try await pomodoro("note(look()); press('toggle'); note(SHOWN.text)", "kalon.settings.minutes = 30")
        #expect(seen == ["timer - _ off idle :: Minutes ; Focus=30(25,40,60) ; Break=5(5,10,15) ; [Start]", "30:00"])
        let ext = try #require(Extension(Project.store.appendingPathComponent("extensions/timer")))
        #expect(ext.id == "timer" && ext.name == "Pomodoro" && ext.permissions.isEmpty)
        let minutes = try #require(ext.settings.first { $0.key == "minutes" })
        #expect(minutes.type == "number")
        for old in 5...90 { #expect(minutes.problem(Double(old)) == nil && minutes.min <= 5 && minutes.max >= 90) }
    }
    @Test(arguments: ["pomodoro", "timer", "focus", "break", "countdown"])
    func pomodoroIsFound(word: String) {
        let home = Home("")
        let model = SettingsModel(file: home.file)
        model.store = Project.store
        #expect(model.find(word).jumps.contains { $0.name == "Pomodoro" })
    }
    @Test func pomodoroFocusBreakFocus() async throws {
        let seen = try await pomodoro(
            """
            press('toggle'); note(look())
            pass(61); note(SHOWN.text)
            pass(25 * 60 - 61); note(said()); note(look())
            pass(5 * 60); note(said()); note(look()); note(waiting())
            press('toggle'); note(look())
            """)
        #expect(
            seen == [
                "timer primary 25:00 on busy :: Focus / Round 1 of 4 ; 25:00 ; bar 0.00 ; [Pause Skip Stop]",
                "23:59",
                "Focus is over. Break: 5 minutes.",
                "cup.and.saucer.fill green 5:00 on busy :: Break / Round 1 of 4 ; 5:00 ; bar 0.00 ; [Pause Skip Stop]",
                "Break is over. Focus: 25 minutes.",
                "timer primary _ off busy :: Focus / Round 2 of 4 ; 25:00 ; Press Start when you are ready. ; [Start Skip Stop]",
                "0",
                "timer primary 25:00 on busy :: Focus / Round 2 of 4 ; 25:00 ; bar 0.00 ; [Pause Skip Stop]",
            ])
    }
    @Test func pomodoroLongBreakAfterFourRounds() async throws {
        let seen = try await pomodoro(
            """
            for i = 1, 4 do
              press('toggle'); pass(25 * 60); note(said())
              if i < 4 then pass(5 * 60); said() end
            end
            note(look())
            pass(15 * 60); note(said()); note(look())
            """)
        #expect(
            seen == [
                "Focus is over. Break: 5 minutes.", "Focus is over. Break: 5 minutes.", "Focus is over. Break: 5 minutes.",
                "Focus is over. Long break: 15 minutes.",
                "cup.and.saucer.fill green 15:00 on busy :: Long break / Round 4 of 4 ; 15:00 ; bar 0.00 ; [Pause Skip Stop]",
                "Long break is over. Focus: 25 minutes.",
                "timer primary _ off busy :: Focus / Round 1 of 4 ; 25:00 ; Press Start when you are ready. ; [Start Skip Stop]",
            ])
    }
    @Test func pomodoroWithoutLongBreaks() async throws {
        let seen = try await pomodoro(
            "press('toggle'); for i = 1, 9 do press('skip') end; note(SHOWN.panel[1].text .. ' ' .. SHOWN.panel[1].detail)",
            "kalon.settings.long_after = 0")
        #expect(seen == ["Break Round 5"])
    }
    @Test func pomodoroStartsByItselfAsChosen() async throws {
        let both = try await pomodoro("press('toggle'); pass(30 * 60); note(SHOWN.text); note(SHOWN.panel[1].text)", "kalon.settings.auto_focus = true")
        #expect(both == ["25:00", "Focus"])
        let neither = try await pomodoro("press('toggle'); pass(25 * 60); note(look()); note(waiting())", "kalon.settings.auto_break = false")
        #expect(
            neither == [
                "cup.and.saucer.fill green _ off busy :: Break / Round 1 of 4 ; 5:00 ; Press Start when you are ready. ; [Start Skip Stop]", "0",
            ])
    }
    @Test func pomodoroPausesAndResumes() async throws {
        let seen = try await pomodoro(
            """
            press('toggle'); pass(10); press('toggle'); note(look()); note(waiting())
            pass(3600); note(SHOWN.text); note(said() == "")
            press('toggle'); note(look()); pass(1); note(SHOWN.text)
            """)
        #expect(
            seen == [
                "pause.circle primary 24:50 off busy :: Focus, paused / Round 1 of 4 ; 24:50 ; bar 0.01 ; [Resume Skip Stop]", "0", "24:50", "true",
                "timer primary 24:50 on busy :: Focus / Round 1 of 4 ; 24:50 ; bar 0.01 ; [Pause Skip Stop]", "24:49",
            ])
    }
    @Test func pomodoroSkipsAndStops() async throws {
        let seen = try await pomodoro(
            """
            press('toggle'); press('skip'); note(SHOWN.panel[1].text .. ' ' .. SHOWN.text)
            press('toggle'); press('skip'); note(SHOWN.panel[1].text .. ' ' .. SHOWN.text .. ' ' .. SHOWN.panel[1].detail)
            pass(25 * 60); pass(5 * 60); said(); press('skip'); note(SHOWN.panel[1].text .. ' ' .. SHOWN.text)
            note(said() == "")
            press('stop'); note(look()); note(waiting())
            press('skip'); note(look())
            """)
        #expect(seen == ["Break 5:00", "Focus 25:00 Round 2 of 4", "Break 5:00", "true", Self.rest, "0", Self.rest])
    }
    /// The Mac slept through the end of a part: it is said once, and nothing races on by itself.
    @Test func pomodoroAfterSleep() async throws {
        let long = try await pomodoro("press('toggle'); sleep(2 * 3600); note(said()); note(look()); note(waiting())")
        #expect(
            long == [
                "Focus is over. Break: 5 minutes.",
                "cup.and.saucer.fill green _ off busy :: Break / Round 1 of 4 ; 5:00 ; Press Start when you are ready. ; [Start Skip Stop]", "0",
            ])
        // Woken a moment after the end, the break begins as usual.
        let short = try await pomodoro("press('toggle'); sleep(25 * 60 + 20); note(said()); note(SHOWN.text)")
        #expect(short == ["Focus is over. Break: 5 minutes.", "5:00"])
        // Woken before the end, the time that passed counts.
        let early = try await pomodoro("press('toggle'); sleep(600); note(SHOWN.text); note(said() == '')")
        #expect(early == ["15:00", "true"])
    }
    /// Another time of day does not make the part longer or shorter, and what is remembered follows it.
    @Test func pomodoroWhenTheClockIsChanged() async throws {
        let seen = try await pomodoro(
            """
            press('toggle'); pass(10); WALL = WALL + 3600; pass(1); note(SHOWN.text); note(SAVED.ends - os.time())
            WALL = WALL - 7200; pass(1); note(SHOWN.text); note(SAVED.ends - os.time())
            """)
        #expect(seen == ["24:49", "1489", "24:48", "1488"])
    }
    private func restarted(_ before: String, later: Int, _ scenario: String, _ setup: String = "") async throws -> [String] {
        let saved = try #require(try await pomodoro(before + "\nnote(kalon.json.encode(SAVED)); note(math.floor(T))", setup).suffix(2).map { $0 })
        try #require(saved.count == 2 && saved[0].hasPrefix("{"), "\(saved)")
        return try await pomodoro(
            scenario, setup + "\nSAVED = kalon.json.decode([==[\(saved[0])]==]); WALL = 1000000 + \(saved[1]) + \(later)")
    }
    @Test func pomodoroGoesOnAfterARestart() async throws {
        let running = try await restarted("press('toggle'); pass(60)", later: 40, "note(look()); pass(1); note(SHOWN.text)")
        #expect(running == ["timer primary 23:20 on busy :: Focus / Round 1 of 4 ; 23:20 ; bar 0.07 ; [Pause Skip Stop]", "23:19"])
        let paused = try await restarted("press('toggle'); pass(60); press('toggle')", later: 5000, "note(SHOWN.text); note(SHOWN.panel[1].text); note(waiting())")
        #expect(paused == ["24:00", "Focus, paused", "0"])
        let ready = try await restarted("press('toggle'); pass(25 * 60); pass(5 * 60)", later: 5000, "note(look()); note(said() == '')")
        #expect(ready == ["timer primary _ off busy :: Focus / Round 2 of 4 ; 25:00 ; Press Start when you are ready. ; [Start Skip Stop]", "true"])
        let over = try await restarted("press('toggle')", later: 4000, "note(said()); note(SHOWN.panel[1].text); note(SHOWN.text); note(waiting())")
        #expect(over == ["Focus is over. Break: 5 minutes.", "Break", "_", "0"].map { $0 == "_" ? "" : $0 })
        // A clock set back while the bar was away gives no more than the whole part.
        let back = try await restarted("press('toggle'); pass(60)", later: -5000, "note(SHOWN.text)")
        #expect(back == ["25:00"])
        // A part that runs keeps its length when the setting changes, and the next one takes the new one.
        let saved = try await pomodoro("press('toggle'); note(kalon.json.encode(SAVED))")
        try #require(saved.count == 1 && saved[0].hasPrefix("{"), "\(saved)")
        let changed = try await pomodoro(
            "note(SHOWN.text); press('skip'); press('skip'); note(SHOWN.text)",
            "kalon.settings.minutes = 40; SAVED = kalon.json.decode([==[\(saved[0])]==])")
        #expect(changed == ["25:00", "40:00"])
    }
    @Test(arguments: [
        "{ state = 'running' }", "{ state = 'paused', part = 'nap', round = 'x', left = -4, length = 0 }", "{ state = 7 }",
        "{ state = 'running', part = 'focus', round = 1, length = 1500, ends = 'soon' }",
    ])
    func pomodoroLeavesBrokenNotesAlone(saved: String) async throws {
        #expect(try await pomodoro("note(look())", "SAVED = \(saved)") == [Self.rest])
    }
    /// Without seconds it wakes once a minute, with them once a second, and not at all when nothing counts.
    @Test func pomodoroWakesOnlyWhenTheTimeShownChanges() async throws {
        let minutes = try await pomodoro(
            "press('toggle'); note(SHOWN.text .. ', ' .. SHOWN.panel[2].text); pass(61); note(SHOWN.text); pass(25 * 60 - 61); note(WOKE)",
            "kalon.settings.seconds = false")
        #expect(minutes == ["25m, 25 min", "24m", "25"])
        let seconds = try await pomodoro("press('toggle'); pass(25 * 60); note(WOKE)", "kalon.settings.auto_break = false")
        #expect(seconds == ["1500"])
    }
    /// The file may be written by hand.
    @Test(arguments: [("0", "1:00"), ("9999", "180:00"), ("'abc'", "25:00"), ("12.7", "12:00")])
    func pomodoroWithAWrongNumberInTheFile(value: String, shown: String) async throws {
        #expect(try await pomodoro("press('toggle'); note(SHOWN.text)", "kalon.settings.minutes = \(value)") == [shown])
    }
    @Test(arguments: [("42", "42"), (" 45 ", "45"), ("007", "7"), ("180", "180")])
    func pomodoroTypedNumber(typed: String, wanted: String) {
        #expect(FeedChoice.number(typed, 1...180) == wanted)
    }
    @Test(arguments: ["0", "9999", "181", "abc", "4a", "", "1.5", "-3", "1e2", "٤"])
    func pomodoroRefusesAWrongNumber(typed: String) {
        #expect(FeedChoice.number(typed, 1...180) == nil)
    }
    /// The real program and a real file: started, ended and started again.
    @Test func pomodoroSurvivesItsProgramEnding() async throws {
        let home = Home()
        let id = "test-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(at: home.folder.appendingPathComponent("extensions"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Project.store.appendingPathComponent("extensions/timer"), to: home.folder.appendingPathComponent("extensions/\(id)"))
        let ext = try #require(Extension.installed(id, home.folder))
        defer {
            FeedSource.shared.forget(id)
            try? FileManager.default.removeItem(at: ext.data)
        }
        let config = Config(user: [:], dir: home.folder)
        let first = ExtensionFeeder(ext, config)
        first.start()
        #expect(await wait(20) { FeedSource.shared.feeds[id] != nil })
        first.send("toggle", nil)
        #expect(await wait { FeedSource.shared.feeds[id]?.running == true })
        try await Task.sleep(for: .milliseconds(2200))
        first.stop()
        FeedSource.shared.forget(id)
        let again = ExtensionFeeder(ext, config)
        again.start()
        defer { again.stop() }
        #expect(await wait(20) { FeedSource.shared.feeds[id]?.active == true })
        let text = try #require(FeedSource.shared.feeds[id]?.text)
        #expect(text.hasPrefix("24:5") && text <= "24:58", "\(text)")
    }
    /// What an extension notifies is a notification under its own name, and leaves what it shows alone.
    @Test func anExtensionMayNotify() async throws {
        NoteSource.shared.remove(nil)
        defer { NoteSource.shared.remove(nil) }
        let feed = try await store(
            "timer", "", "kalon.show { text = 'here' }; kalon.notify('Focus is over.', 'Break: 5 minutes.'); kalon.notify('again', 'at once')\nif true then return end",
            until: { _ in !NoteSource.shared.notes.isEmpty })
        #expect(feed.text == "here")
        #expect(NoteSource.shared.notes.map { [$0.app, $0.title, $0.body] } == [["Test", "Focus is over.", "Break: 5 minutes."]])
    }
    /// Typed into the real field: a good number is sent after a short rest or on Return, a wrong one is not and the row says why.
    @Test func pomodoroNumberField() async throws {
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        Skin.use(try Home().config("[bar]\n"))
        var sent: [String] = []
        let row = FeedChoice(
            text: "Focus", items: [.init(text: "25", icon: nil, choice: "25")], value: "25", other: 1...180, choose: { sent.append($0) })
        let host = NSHostingView(rootView: row.frame(width: 272).fixedSize())
        Rehearsal.unseen = true
        let window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 272, height: 60), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = host
        Rehearsal.hide(window)
        window.orderFrontRegardless()
        defer {
            window.contentView = nil
            window.close()
        }
        try await Task.sleep(for: .milliseconds(300))
        func find(_ view: NSView) -> NSTextField? { (view as? NSTextField).flatMap { $0.isEditable ? $0 : nil } ?? view.subviews.lazy.compactMap(find).first }
        let field = try #require(find(host))
        let low = host.fittingSize.height
        func type(_ words: String) async throws {
            #expect(window.makeFirstResponder(field))
            let editor = try #require(field.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            editor.insertText(words, replacementRange: editor.selectedRange())
            try await Task.sleep(for: .milliseconds(1100))
        }
        for wrong in ["0", "abc", "9999"] {
            try await type(wrong)
            #expect(sent.isEmpty && host.fittingSize.height > low, "\(wrong): \(sent) \(host.fittingSize)")
        }
        try await type("42")
        #expect(sent == ["42"] && host.fittingSize.height == low, "\(sent)")
    }
    /// The panel and the bar in every state, in windows nobody sees. `KALON_POMODORO_PICTURES=FOLDER` saves what they look like there.
    @Test func pomodoroPanelsAsTheyLook() async throws {
        let folder = ProcessInfo.processInfo.environment["KALON_POMODORO_PICTURES"].map { URL(fileURLWithPath: $0) }
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        func was(_ fields: String) -> String { "kalon.load = function() return { \(fields) } end" }
        let states = [
            ("1-at-rest", ""), ("2-other-times", "kalon.settings.minutes = 45; kalon.settings.break_minutes = 8"),
            ("3-focus", was("state = 'running', part = 'focus', round = 2, length = 1500, ends = os.time() + 1122")),
            ("4-break", was("state = 'running', part = 'break', round = 2, length = 300, ends = os.time() + 192")),
            ("5-paused", was("state = 'paused', part = 'focus', round = 3, length = 1500, left = 754")),
            ("6-waiting", was("state = 'waiting', part = 'focus', round = 3")),
            ("7-long-break-minutes", "kalon.settings.seconds = false; " + was("state = 'running', part = 'long', round = 4, length = 900, ends = os.time() + 840")),
        ]
        for theme in ["light", "dark"] {
            var panels: [NSImage] = [], bar: [NSImage] = []
            for (name, setup) in states {
                let feed = try await store("timer", "", setup)
                let home = Home()
                try FileManager.default.createDirectory(at: home.folder.appendingPathComponent("extensions"), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: Project.store.appendingPathComponent("extensions/timer"), to: home.folder.appendingPathComponent("extensions/timer"))
                let config = try home.config("[theme]\nmode = \"\(theme)\"\ncolors = \"\(home.folder.path)/none.json\"\n[bar]\nleft = []\ncenter = []\nright = [\"timer\"]\n")
                Skin.use(config)
                let colors = Theme(config: config, dark: theme == "dark")
                let ground = try #require(colors.roles["surface"])
                let model = FeedModel()
                model.load(try JSONSerialization.data(withJSONObject: feed.panel), trusted: false)
                let view = FeedPanel.Details(widget: "timer", model: model).frame(width: 272).font(face(13)).foregroundStyle(ink("on_surface")).padding(14)
                    .fixedSize()
                let panel = await ControlCenterPictures.settled(view, on: ground, dark: theme == "dark")
                #expect(panel.size.width == 300 && panel.size.height > 60 && panel.size.height < 260, "\(name) \(panel.size)")
                panels.append(panel)
                FeedSource.shared.accept(feed, for: "timer")
                defer { FeedSource.shared.forget("timer") }
                let look = Look(config: config, theme: colors, vertical: false, thickness: 30)
                let widget = WidgetKinds.find("extension").view(Style(name: "timer", look: look))
                widget.refresh()
                widget.frame = NSRect(x: 0, y: 0, width: max(24, widget.length), height: 30)
                bar.append(RecorderPictures.picture(widget as NSView, on: ground))
                if let folder {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try RecorderPictures.save(panel, folder, "\(name)-\(theme)")
                }
            }
            guard let folder else { continue }
            // All side by side, each under what the bar shows then.
            let height = (panels.map(\.size.height).max() ?? 0) + 74
            let sheet = RecorderPictures.draw(NSSize(width: CGFloat(panels.count) * 316 + 16, height: height)) { map in
                NSColor(white: theme == "dark" ? 0.3 : 0.75, alpha: 1).setFill()
                NSRect(origin: .zero, size: map.size).fill()
                for (i, panel) in panels.enumerated() {
                    let x = 16 + CGFloat(i) * 316
                    bar[i].draw(in: NSRect(origin: NSPoint(x: x, y: height - 46), size: bar[i].size))
                    panel.draw(in: NSRect(origin: NSPoint(x: x, y: height - 58 - panel.size.height), size: panel.size))
                }
            }
            try RecorderPictures.save(sheet, folder, "all-\(theme)")
        }
    }
}

extension Permissions {
    /// A click in an extension's panel may change one of its own numbers, within what Settings offers.
    @Test(arguments: [("42", true), ("1", true), ("180", true), ("0", false), ("181", false), ("9999", false), ("abc", false), ("", false), ("4.5", false)])
    func aTypedNumberBecomesASetting(typed: String, allowed: Bool) throws {
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        let home = Home()
        try FileManager.default.createDirectory(at: home.folder.appendingPathComponent("extensions"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Project.store.appendingPathComponent("extensions/timer"), to: home.folder.appendingPathComponent("extensions/timer"))
        Skin.use(try home.config("[bar]\n"))
        let notebook = Notebook()
        Bridges.current = notebook
        #expect(Actions.perform("setting.minutes", by: .stranger, widget: "timer", value: .text(typed)) == allowed)
        #expect(notebook.said == (allowed ? ["put timer.minutes = \(typed)"] : []))
    }
}
