import Foundation
import Testing

@testable import Kalon

@MainActor @Suite struct Permission {
    @Test func aPermissionThatComesLaterIsNoticedOnce() async throws {
        var given = false, asked = 0, came = 0
        let wait = PermissionWait(every: 0.02, given: { asked += 1; return given }) { came += 1 }
        try await Task.sleep(for: .milliseconds(120))
        #expect(came == 0 && asked > 1 && wait.waits)

        given = true
        try await Task.sleep(for: .milliseconds(120))
        #expect(came == 1 && !wait.waits)
        let before = asked
        try await Task.sleep(for: .milliseconds(100))
        #expect(came == 1 && asked == before, "it goes on looking although it has the permission")
    }
    @Test func withThePermissionNobodyWaits() async throws {
        var came = 0
        let wait = PermissionWait(every: 0.02, given: { true }) { came += 1 }
        #expect(!wait.waits)
        try await Task.sleep(for: .milliseconds(80))
        #expect(came == 0)
    }
}
