import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitContacts

extension LogCoverageTests {
    // MARK: Blocks

    @Test func aStoreLogsWhatItRefusesIgnoresAndEndsForThePeopleBlocked() async throws {
        let blocked = BlockedPeople([bob.fingerprint])
        let contacts = store(ada, blocked: blocked)
        await #expect(throws: ContactsError.blocked) { try await contacts.makeRequest(to: bob.publicIdentity) }
        _ = try await contacts.receive(try await store(bob, isLogged: false).makeRequest(to: ada.publicIdentity).data)
        _ = try await contacts.receive(try await store(cat, isLogged: false).makeRequest(to: ada.publicIdentity).data)
        blocked.block(cat.fingerprint)
        _ = try await contacts.snapshot()

        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "contacts", "No contacts file yet: starting empty"),
            Written(.warning, "contacts", "Didn't make a request to \(token(bob)): you blocked them"),
            Written(.debug, "contacts", "Saved nothing: nothing changed"),
            Written(.debug, "contacts", "Ignored a message from \(token(bob)): blocked"),
            Written(.info, "contacts", "Received a request from \(token(cat))"),
            Written(.debug, "contacts", "Ended the requests with people you block")
        ])
        expectNothingPersonal()
    }
}
