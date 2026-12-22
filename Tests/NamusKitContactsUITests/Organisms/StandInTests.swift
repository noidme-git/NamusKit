import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

@Suite("The stand-ins for previews and tests")
struct StandInTests {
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
