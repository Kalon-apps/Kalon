import Foundation
import Testing

@testable import Kalon

/// The networks are there when the page opens, and the search only brings them up to date.
@MainActor @Suite(.serialized) struct WifiNetworks {
    init() { #expect(Project.ready) }

    /// A radio that is not there. Its search ends when the test says so.
    private final class Radio {
        var wifi = Wifi(on: true, connected: true, name: "Used", signal: -50, speed: 100)
        var known: Set<String> = [], remembered: [WifiSender] = []
        private(set) var searches = 0
        private let ends = DispatchSemaphore(value: 0)
        private var found: [WifiSender]?
        func end(_ found: [WifiSender]?) {
            self.found = found
            ends.signal()
        }
        /// A source that runs, as the open page keeps it.
        func source() -> WifiSource {
            let source = WifiSource()
            source.radio = WifiRadio(
                tell: { _ in }, now: { self.wifi }, known: { self.known }, remembered: { self.remembered },
                search: {
                    DispatchQueue.main.sync { self.searches += 1 }
                    _ = self.ends.wait(timeout: .now() + 20)
                    return self.found
                })
            source.turn(on: true)
            return source
        }
    }
    private func heard(_ name: String?, _ signal: Int, locked: Bool = true) -> WifiSender { WifiSender(name: name, signal: signal, locked: locked) }
    private func names(_ source: WifiSource) -> [String] { source.around.map(\.name) }

    @Test func whatMacOSRemembersIsThereBeforeTheSearchEnds() async {
        let radio = Radio()
        radio.known = ["Home"]
        radio.remembered = [heard("Near", -40), heard("Home", -60), heard("Near", -70), heard(nil, -30), heard("", -30)]
        let source = radio.source()
        source.look()
        #expect(await wait(2) { names(source) == ["Home", "Near"] }, "\(source.around)")
        #expect(source.around.last?.signal == -40 && source.around.first?.known == true && source.looking)
        radio.end([heard("Home", -60), heard("New", -50)])
        #expect(await wait(2) { !source.looking } && names(source) == ["Home", "New"], "\(source.around)")
    }
    @Test func aFailedSearchKeepsTheList() async {
        let radio = Radio()
        radio.remembered = [heard("Near", -40)]
        let source = radio.source()
        source.look()
        radio.end([heard("Near", -40), heard("Far", -80)])
        #expect(await wait(2) { !source.looking } && names(source) == ["Near", "Far"])
        source.look()
        radio.end(nil)
        #expect(await wait(2) { !source.looking } && names(source) == ["Near", "Far"])
    }
    @Test func withNothingRememberedTheSearchBringsTheList() async {
        let radio = Radio()
        let source = radio.source()
        source.look()
        #expect(await wait(2) { radio.searches == 1 } && source.looking && source.around.isEmpty)
        radio.end([heard("Near", -40)])
        #expect(await wait(2) { names(source) == ["Near"] })
    }
    /// macOS tells the names only to an app that may know where the Mac is.
    @Test func withoutNamesThereIsNoList() async {
        let radio = Radio()
        radio.remembered = [heard(nil, -40), heard(nil, -50)]
        let source = radio.source()
        source.look()
        radio.end([heard(nil, -40)])
        #expect(await wait(2) { radio.searches == 1 && !source.looking } && source.around.isEmpty)
    }
    @Test func withWifiOffNobodyIsAsked() async throws {
        let radio = Radio()
        radio.wifi.on = false
        radio.remembered = [heard("Near", -40)]
        let source = radio.source()
        source.look()
        try await Task.sleep(for: .milliseconds(100))
        #expect(radio.searches == 0 && !source.looking && source.around.isEmpty)
    }
    @Test func openedAgainDuringASearchItShowsTheListAndSearchesOnce() async throws {
        let radio = Radio()
        radio.remembered = [heard("Near", -40)]
        let source = radio.source()
        source.look()
        source.look()
        #expect(await wait(2) { names(source) == ["Near"] })
        source.turn(on: false)
        #expect(source.around.isEmpty, "a closed page keeps nothing")
        source.turn(on: true)
        source.look()
        #expect(await wait(2) { names(source) == ["Near"] })
        try await Task.sleep(for: .milliseconds(100))
        #expect(radio.searches == 1)
        source.turn(on: false)
        radio.end([heard("Near", -40)])
        #expect(await wait(2) { !source.looking } && source.around.isEmpty, "nor what comes after it closed")
    }
    @Test func aLittleMoreSignalMovesNothing() async {
        let radio = Radio()
        radio.known = ["Home"]
        radio.remembered = [heard("Home", -60), heard("A", -40), heard("B", -42), heard("C", -44), heard("Gone", -46)]
        let source = radio.source()
        source.look()
        #expect(await wait(2) { names(source) == ["Home", "A", "B", "C", "Gone"] })
        radio.end([heard("Home", -60), heard("C", -40), heard("Strong", -41), heard("B", -42), heard("A", -44)])
        #expect(await wait(2) { !source.looking })
        #expect(names(source) == ["Home", "A", "Strong", "B", "C"] && source.around[1].signal == -44, "\(source.around)")
    }
}
