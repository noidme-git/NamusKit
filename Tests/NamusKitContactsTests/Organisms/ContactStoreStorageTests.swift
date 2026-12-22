import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import NamusKitWire
import Testing

struct ContactStoreStorageTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device

    init() {
        ada = Device("Ada", clock: clock)
        bob = Device("Bob", clock: clock)
    }

    @Test("Contacts, requests and blocks are there after a restart")
    func survivesRestart() async throws {
        try await ada.store.save(Contact(
            publicIdentity: Identity().publicIdentity,
            profile: try Profile(name: "Grace", appData: Data([1, 2])),
            nickname: "G",
            isVerified: true,
            dateAdded: clock.now.addingTimeInterval(0.25)
        ))
        _ = try await ada.store.makeRequest(using: try bob.invite(), inPerson: true)
        let carol = Device("Carol", clock: clock)
        _ = try await ada.store.receive(try await carol.store.makeRequest(to: ada.publicIdentity).data)
        try await ada.store.block(Identity().fingerprint)
        let before = try await ada.store.snapshot()

        let restarted = ada.restarted()
        #expect(try await restarted.store.snapshot() == before)
    }

    @Test("A request you declined stays declined after a restart")
    func declinedStaysDeclined() async throws {
        let message = try await bob.store.makeRequest(to: ada.publicIdentity)
        _ = try await ada.store.receive(message.data)
        try await ada.store.declineRequest(from: bob.id)

        let restarted = ada.restarted()
        #expect(try await restarted.store.receive(message.data).ignoredReason == .duplicate)
    }

    @Test("A request sent before a restart is accepted after it, with its contact still verified")
    func waitingRequestSurvives() async throws {
        let message = try await ada.store.makeRequest(using: try bob.invite(), inPerson: true)
        let restarted = ada.restarted()
        _ = try await bob.store.receive(message.data)
        let (_, reply) = try await bob.store.acceptRequest(from: ada.id)
        let added = try #require(try await restarted.store.receive(reply.data).addedContact)
        #expect(added.contact.isVerified)
    }

    @Test("The file starts with the format version, then JSON")
    func fileLayout() async throws {
        try await ada.store.save(Contact(publicIdentity: Identity().publicIdentity, dateAdded: clock.now))
        let file = try #require(ada.files["contacts"])
        #expect(file.first == 1)
        #expect(try JSONSerialization.jsonObject(with: file.dropFirst()) is [String: Any])
    }

    @Test("A file it can't read is left as it is, and every call throws until it's removed")
    func unreadableFile() async throws {
        // The format's version, then something that isn't its JSON.
        let damaged = Data([1]) + Data("not a contacts file".utf8)
        ada.files["contacts"] = damaged
        await #expect(throws: ContactsError.malformedStoredData) { try await ada.store.snapshot() }
        await #expect(throws: ContactsError.malformedStoredData) {
            try await ada.store.save(Contact(publicIdentity: Identity().publicIdentity, dateAdded: clock.now))
        }
        let message = try await bob.store.makeRequest(to: ada.publicIdentity)
        await #expect(throws: ContactsError.malformedStoredData) { try await ada.store.receive(message.data) }
        #expect(ada.files["contacts"] == damaged)

        try await ada.store.removeAll()
        #expect(try await ada.store.snapshot() == ContactStore.Snapshot())
    }

    @Test("A file a newer version wrote is refused, not overwritten")
    func newerVersion() async throws {
        let newer = Data([2]) + Data("{}".utf8)
        ada.files["contacts"] = newer
        await #expect(throws: ContactsError.unsupportedVersion) { try await ada.store.snapshot() }
        await #expect(throws: ContactsError.unsupportedVersion) { try await ada.store.block(Identity().fingerprint) }
        #expect(ada.files["contacts"] == newer)
    }

    @Test("While the files are locked, calls rethrow and nothing is lost; once unlocked, everything is there")
    func lockedFiles() async throws {
        let grace = Contact(
            publicIdentity: Identity().publicIdentity,
            profile: Profile(name: "Grace"),
            dateAdded: clock.now
        )
        try await ada.store.save(grace)
        let restarted = ada.restarted()

        ada.files.isLocked = true
        await #expect(throws: TestFileStore.Unavailable()) { try await restarted.store.snapshot() }
        await #expect(throws: TestFileStore.Unavailable()) { try await restarted.store.block(Identity().fingerprint) }

        ada.files.isLocked = false
        #expect(try await restarted.store.load(grace.id) == grace)
    }

    @Test("A save that fails changes nothing")
    func failedSave() async throws {
        let grace = Contact(publicIdentity: Identity().publicIdentity, dateAdded: clock.now)
        ada.files.refusesWrites = true
        await #expect(throws: TestFileStore.Unavailable()) { try await ada.store.save(grace) }
        #expect(try await ada.store.load(grace.id) == nil)

        let message = try await bob.store.makeRequest(to: ada.publicIdentity)
        await #expect(throws: TestFileStore.Unavailable()) { try await ada.store.receive(message.data) }
        #expect(try await ada.store.snapshot().requests.isEmpty)

        ada.files.refusesWrites = false
        try await ada.store.save(grace)
        #expect(try await ada.store.load(grace.id) == grace)
        #expect(try await ada.store.receive(message.data).receivedRequest != nil, "the failed receive changed nothing")
    }

    @Test("A change that changes nothing writes nothing")
    func noChangeNoWrite() async throws {
        try await ada.store.save(Contact(publicIdentity: Identity().publicIdentity, dateAdded: clock.now))
        let saves = ada.files.saveCount
        try await ada.store.unblock(Identity().fingerprint)
        try await ada.store.remove(Identity().fingerprint)
        _ = try await ada.store.snapshot()
        #expect(ada.files.saveCount == saves)
    }

    @Test("Records whose keys don't parse are left out, and the rest load")
    func badRecordsAreLeftOut() async throws {
        let grace = Contact(
            publicIdentity: Identity().publicIdentity,
            profile: Profile(name: "Grace"),
            dateAdded: clock.now
        )
        try await ada.store.save(grace)
        let file = try #require(ada.files["contacts"])
        var document = try #require(try JSONSerialization.jsonObject(with: file.dropFirst()) as? [String: Any])
        var contacts = try #require(document["contacts"] as? [[String: Any]])
        var broken = try #require(contacts.first)
        broken["publicIdentity"] = Data([1, 2, 3]).base64EncodedString()
        contacts.append(broken)
        document["contacts"] = contacts
        document["blocked"] = [Data([4, 5]).base64EncodedString()]
        ada.files["contacts"] = Data([1]) + (try JSONSerialization.data(withJSONObject: document))

        let restarted = ada.restarted()
        let snapshot = try await restarted.store.snapshot()
        #expect(snapshot.contacts == [grace])
        #expect(snapshot.blockedIDs.isEmpty)
    }

    @Test("Handled messages are forgotten once a copy would be refused as expired anyway")
    func handledMessagesAreForgotten() async throws {
        let limits = ContactStore.Limits(requestLifetime: .seconds(3_600))
        let ada = Device("Ada", clock: clock, limits: limits)
        let message = try await bob.store.makeRequest(to: ada.publicIdentity)
        _ = try await ada.store.receive(message.data)
        try await ada.store.declineRequest(from: bob.id)
        #expect(try StoredContacts.decode(try #require(ada.files["contacts"])).handledRequests.count == 1)

        clock.advance(by: 3_600)
        try await ada.store.block(Identity().fingerprint) // Any change saves the pruned state.
        #expect(try StoredContacts.decode(try #require(ada.files["contacts"])).handledRequests.isEmpty)
        #expect(try await ada.store.receive(message.data).ignoredReason == .expired)
    }
}
