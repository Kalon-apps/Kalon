import Foundation
import Testing

@testable import Kalon

/// Galene ends, and Kalon opens it again. Nothing here is real: a Mac made of words, whose clock runs as fast as it can.
@Suite struct KeepingGalene {
    private final class Pretend {
        static let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
        var wanted = true, running = false, there = true, whole = true, refuses: String?
        var paused: Date?, ends: [Date] = [], now = Pretend.start, said: [String] = []
        /// Runs whenever time passes.
        var meanwhile: (Pretend) -> Void = { _ in }
        var elapsed: Double { now.timeIntervalSince(Self.start) }
        private var waiting: [(at: Date, act: () -> Void)] = []
        lazy var keeper = another()

        func another() -> GaleneKeeper {
            var mac = GaleneKeeper.Mac()
            mac.wanted = { [unowned self] in wanted }
            mac.runs = { [unowned self] in running }
            mac.there = { [unowned self] _ in there }
            mac.whole = { [unowned self] _ in whole }
            mac.open = { [unowned self] place, done in
                said.append("open " + place.lastPathComponent)
                running = refuses == nil
                done(refuses)
            }
            mac.tell = { [unowned self] title, _ in said.append(title) }
            mac.paused = { [unowned self] in paused }
            mac.read = { [unowned self] in ends }
            mac.write = { [unowned self] in ends = $0 }
            mac.now = { [unowned self] in now }
            mac.after = { [unowned self] seconds, act in waiting.append((now + seconds, act)) }
            let keeper = GaleneKeeper(mac)
            keeper.began(at: URL(fileURLWithPath: "/Applications/Galene.app"))
            return keeper
        }
        func end() {
            running = false
            keeper.ended()
            while !waiting.isEmpty {
                let next = waiting.removeFirst()
                now = max(now, next.at)
                meanwhile(self)
                next.act()
            }
        }
    }
    private let open = "open Galene.app"

    @Test func itIsBackAfterThreeSeconds() {
        let mac = Pretend()
        mac.end()
        #expect(mac.said == [open] && mac.elapsed == 3)
    }
    @Test func onlyWhileItIsOnTheList() {
        let mac = Pretend()
        mac.wanted = false
        mac.end()
        #expect(mac.said == [])
        #expect(GaleneKeeper.listed("dev.thyra.Thyra\ndev.galene.Galene\n") && GaleneKeeper.listed("DEV.galene.galene"))
        #expect(!GaleneKeeper.listed("") && !GaleneKeeper.listed("dev.galene.Galene.dev\ndev.kalon.Kalon\n"))
    }
    @Test func oneThatRunsAgainIsLeftAlone() {
        let mac = Pretend()
        mac.meanwhile = { $0.running = true }
        mac.end()
        #expect(mac.said == [] && mac.ends == [])
    }
    @Test func aPauseHoldsAndEndsByItself() {
        let mac = Pretend()
        mac.paused = Pretend.start - 20
        mac.end()
        #expect(mac.said == [open] && mac.elapsed == 100)
        for old in [Pretend.start - 120, Pretend.start + 86400] {
            let mac = Pretend()
            mac.paused = old
            mac.end()
            #expect(mac.said == [open] && mac.elapsed == 3)
        }
    }
    @Test func nothingIsOpenedWhileTheMacShutsDown() {
        let mac = Pretend()
        mac.keeper.leaving = Pretend.start
        mac.end()
        #expect(mac.said == [open] && mac.elapsed == 120, "someone cancelled it after all")
    }
    @Test func anUnfinishedCopyIsNotOpened() {
        let mac = Pretend()
        mac.whole = false
        mac.meanwhile = { $0.whole = $0.elapsed >= 20 }
        mac.end()
        #expect(mac.said == [open] && mac.elapsed == 23)
        let gone = Pretend()
        (gone.there, gone.whole) = (false, false)
        gone.end()
        #expect(gone.said == [] && gone.elapsed < 180)
        let broken = Pretend()
        broken.whole = false
        broken.end()
        #expect(broken.said == ["Galene was not opened again"])
    }
    @Test func threeEndsInAMinuteAreEnough() {
        let mac = Pretend()
        for _ in 0..<4 { mac.end() }
        #expect(mac.said == [open, open, "Galene keeps ending"], "told once")
        mac.now += 300
        mac.end()
        #expect(mac.said.last == open)
    }
    @Test func theCountOutlivesKalon() {
        let mac = Pretend()
        for _ in 0..<3 {
            mac.keeper = mac.another()
            mac.end()
        }
        #expect(mac.said == [open, open, "Galene keeps ending"])
    }
    @Test func aRefusalIsReported() {
        let mac = Pretend()
        mac.refuses = "no"
        mac.end()
        #expect(mac.said == [open, "Galene could not be opened again"])
    }
}
