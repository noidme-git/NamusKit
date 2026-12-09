import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

@Suite("The stand-ins for previews and tests")
struct StandInTests {
    @Test("Mutes in memory end on time, replace each other, and go when unmuted")
    func mutes() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let mutes = InMemoryMuteStore(now: { clock.date })
        #expect(try await mutes.muteEnd(for: Cast.ada.id) == nil)

        try await mutes.mute(Cast.ada.id, until: testStartDate + 60)
        #expect(try await mutes.muteEnd(for: Cast.ada.id) == testStartDate + 60)
        #expect(try await mutes.muteEnd(for: Cast.bob.id) == nil)

        try await mutes.mute(Cast.ada.id, until: .distantFuture)
        #expect(try await mutes.muteEnd(for: Cast.ada.id) == .distantFuture)
        try await mutes.mute(Cast.ada.id, until: testStartDate + 60)
        clock.advance(by: .seconds(60))
        #expect(try await mutes.muteEnd(for: Cast.ada.id) == nil)

        try await mutes.mute(Cast.ada.id, until: .distantFuture)
        try await mutes.unmute(Cast.ada.id)
        #expect(try await mutes.muteEnd(for: Cast.ada.id) == nil)
    }

    @Test("A delivery in memory keeps what it's handed, in order, and sends nothing")
    func delivery() async throws {
        let sender = ContactStore(identity: Cast.ada, files: InMemoryFileStore(), now: { testStartDate })
        let first = try await sender.makeRequest(to: Cast.bob.publicIdentity)
        let second = try await sender.makeRequest(to: Cast.cleo.publicIdentity)
        let delivery = InMemoryContactMessageDelivery()
        #expect(delivery.messages.isEmpty)

        try await delivery.deliver(first)
        try await delivery.deliver(second)

        #expect(delivery.messages == [first, second])
    }
}
