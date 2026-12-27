import AppKit
import CoreAudio
import Testing

@testable import Kalon

@MainActor @Suite struct ControlCenter {
    init() { #expect(Project.ready) }
    private func setting(_ key: String) -> Setting { SettingsList.of("control").first { $0.key == key }! }

    @Test func theSettingsListAndTheCodeNameTheSameThings() {
        #expect(Set(setting("pages").options) == Set(ControlPage.all.map(\.id)).subtracting(["home"]))
        #expect(Set(setting("shortcuts").options) == Set(Shortcut.all.map(\.id)) && setting("small").options == setting("shortcuts").options)
        #expect(setting("cards").options.allSatisfy { HomeCard(rawValue: $0) != nil })
        for shortcut in Shortcut.all {
            #expect(Actions.isNamed(shortcut.action))
            if let page = shortcut.page { #expect(ControlPage.find(page) != nil) }
        }
        for page in ControlPage.all { if let settings = page.settings { #expect(Actions.isNamed(settings)) } }
    }
    @Test func theOrderIsThePersonsAndUnknownNamesAreExplained() {
        let folder = URL(fileURLWithPath: "/nowhere")
        let good = ControlPanel.Choice(Config(user: ["control": ["pages": ["system", "sound"], "cards": [Any]()] as Table], dir: folder))
        #expect(good.pages.map(\.id) == ["system", "sound"] && good.cards.isEmpty)
        let bad = Config(user: ["control": ["pages": ["sond"]] as Table], dir: folder)
        #expect(bad.problems.count == 1 && bad.problems[0].contains("sond"))
        #expect(ControlPanel.Choice(bad).pages.count >= 8)
    }
    @Test func aPageCanBeOpenedDirectly() {
        #expect(PanelKinds.find("control.sound")?.name == "control" && PanelKinds.find("nothing") == nil)
        #expect(PanelRequest(kind: "control.sound", anchor: .zero, bar: .zero, edge: "top").page == "sound")
    }
    @Test func aSourceStopsWhenTheLastOneLetsGo() async {
        final class Quiet: Source {}
        func turn() async { await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } } }
        let source = Quiet()
        var first: Keep? = Keep([source])
        var second: Keep? = Keep([source])
        first = nil
        await turn()
        #expect(source.running)
        second = nil
        // Not yet: a panel that closes lets go while SwiftUI takes its views apart, and news at that moment ends the program.
        #expect(source.running)
        await turn()
        #expect(!source.running)
        _ = (first, second)
    }
    @Test func goingFromOnePageToTheNextStartsNothingAgain() async {
        final class Counts: Source {
            var starts = 0
            override func start() { starts += 1 }
        }
        let source = Counts()
        var keep: Keep? = Keep([source])
        keep = nil
        keep = Keep([source])
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        #expect(source.starts == 1 && source.running)
        _ = keep
    }
}

@MainActor @Suite struct AppSound {
    /// Two seconds' worth of a steady tone, two channels side by side.
    private func pass(_ gain: Gain, channels: Int = 2, extra: Bool = false) -> [Float] {
        let frames = 64
        var app = [Float](repeating: 0.5, count: frames * 2)
        var voice = [Float](repeating: 0.9, count: frames)
        var out = [Float](repeating: 7, count: frames * channels)
        app.withUnsafeMutableBytes { app in
            voice.withUnsafeMutableBytes { voice in
                out.withUnsafeMutableBytes { out in
                    let input = AudioBufferList.allocate(maximumBuffers: extra ? 2 : 1)
                    let output = AudioBufferList.allocate(maximumBuffers: 1)
                    if extra { input[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(voice.count), mData: voice.baseAddress) }
                    input[extra ? 1 : 0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(app.count), mData: app.baseAddress)
                    output[0] = AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32(out.count), mData: out.baseAddress)
                    gain.pass(input.unsafePointer, output.unsafeMutablePointer)
                    free(input.unsafeMutablePointer)
                    free(output.unsafeMutablePointer)
                }
            }
        }
        return out
    }
    @Test func soundComesOutAtTheChosenLevel() {
        #expect(pass(Gain(0.5)).allSatisfy { abs($0 - 0.25) < 0.0001 })
        #expect(pass(Gain(0)).allSatisfy { $0 == 0 })
    }
    @Test func aChangeSlidesInsteadOfJumping() {
        let gain = Gain(1)
        gain.wanted.pointee = 0
        let first = pass(gain)
        #expect(first[0] == 0.5 && first[126] < 0.02)
        for index in stride(from: 2, to: 128, by: 2) { #expect(first[index - 2] - first[index] < 0.01 && first[index] <= first[index - 2]) }
        #expect(pass(gain).allSatisfy { $0 == 0 })
    }
    /// Some devices hand over left and right one after the other instead of side by side.
    @Test func leftAndRightMayComeApart() {
        var left = [Float](repeating: 0.2, count: 8)
        var right = [Float](repeating: 0.6, count: 8)
        var out = [Float](repeating: 7, count: 16)
        left.withUnsafeMutableBytes { left in
            right.withUnsafeMutableBytes { right in
                out.withUnsafeMutableBytes { out in
                    let input = AudioBufferList.allocate(maximumBuffers: 2)
                    let output = AudioBufferList.allocate(maximumBuffers: 1)
                    input[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 32, mData: left.baseAddress)
                    input[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 32, mData: right.baseAddress)
                    output[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 64, mData: out.baseAddress)
                    Gain(1).pass(input.unsafePointer, output.unsafeMutablePointer)
                    free(input.unsafeMutablePointer)
                    free(output.unsafeMutablePointer)
                }
            }
        }
        #expect(out[0] == 0.2 && out[1] == 0.6 && out[14] == 0.2)
    }
    @Test func aHeadsetsOwnMicrophoneIsNotPlayedBack() { #expect(pass(Gain(1), extra: true).allSatisfy { $0 == 0.5 }) }
    @Test func devicesWithMoreSpeakersGetSilenceOnTheRest() {
        let out = pass(Gain(1), channels: 4)
        #expect(out[0] == 0.5 && out[1] == 0.5 && out[2] == 0 && out[3] == 0)
    }
}

@MainActor @Suite struct WeatherReading {
    @Test func anErrorIsNoAnswer() throws {
        func answer(_ status: Int) throws -> URLResponse {
            try #require(HTTPURLResponse(url: URL(string: "https://a.example")!, statusCode: status, httpVersion: nil, headerFields: nil))
        }
        #expect(throws: Never.self) { try Net.check(answer(200)) }
        #expect(throws: URLError.self) { try Net.check(answer(429)) }
    }
    @Test func readsAnAnswer() throws {
        let answer: Table = [
            "current": ["temperature_2m": 7.6, "apparent_temperature": 5, "weather_code": 61, "is_day": 0, "wind_speed_10m": 12.2, "relative_humidity_2m": 81]
                as Table,
            "daily": [
                "time": [1000, 87400], "weather_code": [3, 0], "temperature_2m_max": [9, 11.5], "temperature_2m_min": [2, 3],
                "precipitation_probability_max": [40, NSNull()],
            ] as Table,
            "utc_offset_seconds": 19800,
            "hourly": ["time": [1000, 4600, 8200], "temperature_2m": [7, 8, 9], "weather_code": [0, 1, 2], "is_day": [0, 1, 1]] as Table,
        ]
        let weather = try #require(
            WeatherSource.read(JSONSerialization.data(withJSONObject: answer), place: "Town", asked: "town/c", now: Date(timeIntervalSince1970: 2000)))
        #expect(
            weather.degrees == 7.6 && weather.code == 61 && !weather.isDay && weather.days.count == 2 && weather.days[1].rain == 0
                && weather.hours.map(\.degrees) == [8, 9])
        #expect(weather.says(Date(timeIntervalSince1970: 0), .dateTime.hour(.twoDigits(amPM: .omitted)).minute()).contains("5"))
        #expect(Weather.look(61).icon == "cloud.rain.fill" && Weather.look(0, day: false).icon == "moon.stars.fill")
    }
    @Test func aBrokenAnswerIsNoWeather() {
        #expect(WeatherSource.read(Data("{}".utf8), place: "", asked: "") == nil && WeatherSource.read(Data("<html>".utf8), place: "", asked: "") == nil)
    }
}

@Suite(.serialized) struct GraphsAndLid {
    init() { #expect(Project.ready) }
    @Test func theGraphIsThereWhenThePageOpens() throws {
        let trail = LoadTrail()
        for _ in 0..<40 { trail.note() }
        #expect(trail.past.count == LoadTrail.length)
        #expect(trail.past.allSatisfy { (0...1).contains($0.processor) && $0.memory > 0 })
        // It travels to the panel with the request, small enough not to matter.
        var request = PanelRequest(kind: "control.system", anchor: .zero, bar: .zero, edge: "top")
        request.past = trail.past
        let line = Wire.line(PanelOrder.open(request))
        #expect(line.count < 4000)
        guard case .open(let read)? = Wire.read(PanelOrder.self, line) else {
            Issue.record("not an open order")
            return
        }
        let source = SystemSource()
        source.begin(with: read.past ?? [])
        source.turn(on: true)
        #expect(source.history.count == LoadTrail.length && source.load.processor == Double(trail.past.last!.processor))
        source.turn(on: false)
        #expect(source.history.isEmpty)
    }
    @Test func nothingIsKeptWhenNobodyCanSeeIt() throws {
        func wanted(_ text: String) throws -> Bool { LoadTrail.wanted(Config(user: try Toml.parse(text), dir: URL(fileURLWithPath: "/tmp"))) }
        #expect(try wanted(""))
        #expect(try !wanted("[control]\npages = [\"sound\"]"))
        #expect(try !wanted("[control]\nremember = false"))
    }
    @Test func theLidLetsGoBeforeTheBatteryIsEmpty() {
        #expect(LidSource.mayStay(Battery(percent: 60)))
        #expect(!LidSource.mayStay(Battery(percent: LidSource.reserve)))
        #expect(LidSource.mayStay(Battery(percent: 3, plugged: true)))
        #expect(LidSource.mayStay(nil))
    }
}

@Suite struct ChoosingIcons {
    @Test func eachIconHasASwitchAndTheHiddenOnesStayInTheList() {
        func icon(_ app: String, _ index: Int, of count: Int) -> MenuBarIcon {
            MenuBarIcon(
                id: MenuBarIcon.name("com.\(app)", index, of: count), name: app, bundle: "com.\(app)", pid: 1, index: index,
                element: AXUIElementCreateSystemWide(), hint: "\(app): \(index)")
        }
        let icons = [icon("One", 0, of: 1), icon("Two", 0, of: 2), icon("Two", 1, of: 2)]
        let seen = SeenIcon.list(icons)
        #expect(Set(seen.map(\.id)).count == 3 && seen[0].id == "One")
        // Hiding one of an app's icons leaves the other. An app's name still hides all of it.
        #expect(icons.filter { !$0.isHidden(by: [seen[1].id]) }.count == 2)
        #expect(icons.filter { !$0.isHidden(by: ["Two"]) }.count == 1)
        #expect(SeenIcon.all(hidden: ["An app that is gone"]).last?.name == "An app that is gone")
    }
}
