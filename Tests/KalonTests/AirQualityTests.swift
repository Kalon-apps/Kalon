import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// The store's Air Quality extension, with made-up answers from open-meteo.com.
extension Extensions {
    private static let inAthens = "kalon.settings.city = 'Athens'"
    /// The city, then the air. `values` is what stands in "current".
    private static func air(_ values: String) -> String {
        """
        kalon.http = function(u)
          if u:find('geocoding') then return '{"results":[{"name":"Athens","latitude":37.98,"longitude":23.72}]}' end
          return '{"current":{\(values)}}'
        end
        """
    }
    /// Keeps what was shown and asked for, runs the interval `times` times and then shows what `say` makes of it.
    private static func rounds(_ times: Int, _ say: String = "last") -> String {
        """
        local last, asked, saved = nil, {}, nil
        local show, http = kalon.show, kalon.http
        kalon.show = function(t) last = t end
        kalon.http = function(u) asked[#asked + 1] = u; return http(u) end
        kalon.save = function(t) saved = t end
        kalon.after = function() return {} end
        kalon.cancel = function() end
        kalon.every = function(_, f) for _ = 1, \(times) do f() end; show(\(say)) end
        """
    }
    private func row(_ feed: Feed, _ text: String) -> Kalon.Table? { feed.panel.first { $0["text"] as? String == text } }

    /// Every number in one run: the answers come one after another, and each is noted as number, level, colour.
    @Test(arguments: [
        (
            "US",
            [
                "0 Good green", "50 Good green", "51 Moderate yellow", "100 Moderate yellow", "101 Unhealthy for Sensitive Groups orange",
                "150 Unhealthy for Sensitive Groups orange", "151 Unhealthy red", "200 Unhealthy red", "201 Very Unhealthy purple",
                "300 Very Unhealthy purple", "301 Hazardous pink", "612 Hazardous pink",
            ]
        ),
        (
            "European",
            [
                "0 Good teal", "20 Good teal", "21 Fair green", "40 Fair green", "41 Moderate yellow", "60 Moderate yellow", "61 Poor orange",
                "80 Poor orange", "81 Very poor red", "100 Very poor red", "101 Extremely poor purple",
            ]
        ),
    ])
    func airLevelsAtTheirBorders(scale: String, wanted: [String]) async throws {
        let key = scale == "US" ? "us_aqi" : "european_aqi"
        let numbers = wanted.map { String($0.prefix { $0 != " " }) }.joined(separator: ", ")
        let answers = """
            local numbers, n, seen = { \(numbers) }, 0, {}
            kalon.http = function(u)
              if u:find('geocoding') then return '{"results":[{"name":"Athens","latitude":37.98,"longitude":23.72}]}' end
              n = n + 1
              return '{"current":{"\(key)":' .. numbers[n] .. '}}'
            end
            local show = kalon.show
            kalon.show = function(t)
              assert(t.icon == 'aqi.medium' and t.panel[2].text == t.text and t.panel[2].size == 'big' and t.panel[3].strong and not t.panel[3].size)
              seen[#seen + 1] = t.text .. ' ' .. t.panel[3].text .. ' ' .. t.color
            end
            kalon.every = function(_, f) for _ = 1, #numbers do f() end; show { text = table.concat(seen, ';') } end
            """
        // The whole test run starting up beside it can hold the helper back for more than the usual five seconds.
        let feed = try await store("air-quality", answers, Self.inAthens + "\nkalon.settings.scale = '\(scale)'", seconds: 30)
        #expect(feed.text.components(separatedBy: ";") == wanted)
    }
    @Test func airPanelSaysItAll() async throws {
        let values = #""us_aqi":62,"pm2_5":16.7,"pm10":19.3,"ozone":13,"nitrogen_dioxide":42.7,"sulphur_dioxide":8.5,"carbon_monoxide":315"#
        let feed = try await store("air-quality", Self.air(values), Self.inAthens)
        #expect(
            words(feed) == """
                Athens | 
                62 | 
                Moderate | 
                Fine, unless dirty air easily bothers you. | 
                PM2.5 | 17 µg/m³
                PM10 | 19 µg/m³
                Ozone | 13 µg/m³
                Nitrogen dioxide | 43 µg/m³
                Sulfur dioxide | 8 µg/m³
                Carbon monoxide | 315 µg/m³
                """)
    }
    @Test func airAsksOnlyForWhatItShows() async throws {
        let feed = try await store(
            "air-quality", Self.air(#""european_aqi":30"#), Self.inAthens + "\nkalon.settings.scale = 'European'\n" + Self.rounds(1, "{ text = table.concat(asked, ' ') }"))
        #expect(
            feed.text.hasSuffix(
                "air-quality-api.open-meteo.com/v1/air-quality?latitude=37.98&longitude=23.72&current=european_aqi,pm2_5,pm10,ozone,nitrogen_dioxide,sulphur_dioxide,carbon_monoxide"
            ), "\(feed.text)")
    }
    @Test func airColorCanBeSwitchedOff() async throws {
        let feed = try await store("air-quality", Self.air(#""us_aqi":160"#), Self.inAthens + "\nkalon.settings.color = false")
        #expect(feed.text == "160" && feed.color == nil)
    }
    @Test func airWithoutACityLeadsToItsSettings() async throws {
        let feed = try await store("air-quality", "")
        #expect(feed.text == "Set a city" && feed.panel.contains { $0["action"] as? String == "settings.widget.air-quality" })
    }
    @Test func airOfAnUnknownCity() async throws {
        let feed = try await store("air-quality", #"kalon.http = function() return '{"generationtime_ms":0.3}' end"#, "kalon.settings.city = 'Nowhere'")
        #expect(feed.text == "No such city" && feed.panel.contains { $0["action"] as? String == "settings.widget.air-quality" })
    }
    @Test(arguments: ["return nil", "return '<html>Please sign in</html>'"])
    func airOffline(answer: String) async throws {
        let feed = try await store("air-quality", "kalon.http = function() \(answer) end", Self.inAthens)
        #expect(feed.text == "Offline" && !feed.panel.isEmpty)
    }
    @Test func theLastAirStaysWhenOffline() async throws {
        let answers = """
            local n = 0
            kalon.http = function(u)
              if u:find('geocoding') then return '{"results":[{"name":"Athens","latitude":37.98,"longitude":23.72}]}' end
              n = n + 1
              if n == 1 then return '{"current":{"us_aqi":42}}' end
            end
            """
        let feed = try await store("air-quality", answers, Self.inAthens + "\n" + Self.rounds(3))
        #expect(feed.text == "42")
    }
    /// A bar that starts before the Wi-Fi is there asks again after a moment, and not only after the whole interval.
    @Test(arguments: [1, 2])
    func airAsksAgainSoon(fails: Int) async throws {
        let answers = """
            local asked, after = 0, kalon.after
            kalon.after = function(_, f) return after(0.1, f) end
            kalon.http = function(u)
              asked = asked + 1
              if asked == \(fails) then return nil end
              if u:find('geocoding') then return '{"results":[{"name":"Athens","latitude":37.98,"longitude":23.72}]}' end
              return '{"current":{"us_aqi":42}}'
            end
            """
        #expect(try await store("air-quality", answers, Self.inAthens, until: { $0.text == "42" }).text == "42")
    }
    @Test func airWithoutValuesSaysSo() async throws {
        let none = try await store("air-quality", Self.air(#""us_aqi":null,"pm2_5":null"#), Self.inAthens)
        #expect(none.text == "No data" && none.color == nil && row(none, "No air quality data for this place right now.") != nil)
        #expect(row(none, "PM2.5")?["detail"] as? String == "–")
        let some = try await store("air-quality", Self.air(#""us_aqi":12,"ozone":null,"pm10":3"#), Self.inAthens)
        #expect(some.text == "12" && row(some, "Ozone")?["detail"] as? String == "–" && row(some, "PM10")?["detail"] as? String == "3 µg/m³")
    }
    @Test func airOfACityWithSpecialCharacters() async throws {
        let feed = try await store(
            "air-quality", Self.air(#""us_aqi":5"#), "kalon.settings.city = [[São & \"L'Aquila\"?#]]\n" + Self.rounds(1, "{ text = asked[1] }"))
        #expect(feed.text.hasSuffix("&name=S%C3%A3o%20%26%20%22L%27Aquila%22%3F%23"), "\(feed.text)")
    }
    @Test func airLooksTheCityUpOnce() async throws {
        let count = "{ text = #asked .. ' ' .. tostring(saved and saved.city) }"
        let first = try await store("air-quality", Self.air(#""us_aqi":5"#), Self.inAthens + "\n" + Self.rounds(3, count))
        #expect(first.text == "4 Athens")  // the city once, the air three times
        let kept = "kalon.load = function() return { city = 'Athens', name = 'Athens', latitude = 37.98, longitude = 23.72 } end"
        let again = try await store("air-quality", Self.air(#""us_aqi":5"#), Self.inAthens + "\n" + kept + "\n" + Self.rounds(1, count))
        #expect(again.text == "1 nil")
        let moved = try await store("air-quality", Self.air(#""us_aqi":5"#), "kalon.settings.city = 'Patras'\n" + kept + "\n" + Self.rounds(1, count))
        #expect(moved.text == "2 Patras")
    }
    @Test func searchingAqiFindsAirQuality() {
        let home = Home("")
        let model = SettingsModel(file: home.file)
        model.store = Project.store
        #expect(model.find("aqi").jumps.contains { $0.name == "Air Quality" })
    }
    /// The panel with made-up values, in a window nobody sees. `KALON_AIR_PICTURES=FOLDER` saves what it looks like there.
    @Test func airPanelAsItLooks() async throws {
        let values = #""us_aqi":132,"pm2_5":48.2,"pm10":71,"ozone":64,"nitrogen_dioxide":33,"sulphur_dioxide":9,"carbon_monoxide":410"#
        let feed = try await store("air-quality", Self.air(values), Self.inAthens)
        let folder = ProcessInfo.processInfo.environment["KALON_AIR_PICTURES"].map { URL(fileURLWithPath: $0) }
        for theme in ["light", "dark"] {
            let home = Home()
            Skin.use(try home.config("[theme]\nmode = \"\(theme)\"\ncolors = \"\(home.folder.path)/none.json\""))
            FeedModel.shared.load(try JSONSerialization.data(withJSONObject: feed.panel), trusted: false)
            Rehearsal.unseen = true
            let content = FeedPanel.Details(widget: "air-quality").frame(width: 272).font(face(13)).foregroundStyle(ink("on_surface")).padding(14)
                .background(ink("surface")).fixedSize()
            let host = NSHostingView(rootView: content)
            let window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 300, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.appearance = NSAppearance(named: Skin.theme.dark ? .darkAqua : .aqua)
            window.contentView = host
            Rehearsal.hide(window)
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(350))
            window.setContentSize(host.fittingSize)
            try await Task.sleep(for: .milliseconds(150))
            host.layoutSubtreeIfNeeded()
            #expect(host.bounds.width == 300 && host.bounds.height > 100 && host.bounds.height < 450, "\(host.bounds.size)")
            if let folder, let map = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: map)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try map.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("air-quality-\(theme).png"))
            }
            window.contentView = nil
            window.close()
        }
    }
}
