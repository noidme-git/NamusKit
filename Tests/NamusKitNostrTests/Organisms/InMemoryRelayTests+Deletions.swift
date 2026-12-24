import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// How the in-memory relay takes deletions (NIP-09): only an author's own events go, by ID, and by address those
/// dated up to the deletion; what went is refused when it comes again, and a newer version is taken. A deletion that
/// names nothing or a deletion is refused, and by default one that names no kind or another author's address, as the
/// deletions vectors record; those two are an operator's checks, which a relay may leave off.
extension InMemoryRelayTests {
    /// `key`'s deletion of the events `ids` names, of `kinds`, and of the versions at `addresses`, dated `seconds`
    /// after the clock's start.
    func deletion(
        of ids: [Event.ID] = [],
        kinds: Set<Event.Kind> = [],
        addresses: [Event.Address] = [],
        by key: PrivateKey = alice,
        after seconds: Int
    ) throws -> Event {
        try UnsignedEvent.deletion(
            of: ids,
            kinds: kinds,
            addresses: addresses,
            by: key.publicKey,
            createdAt: clock.startDate.addingTimeInterval(Double(seconds))
        ).signed(with: key)
    }

    @Test func aDeletionByIDTakesTheAuthorsEventDownAndRefusesItAfter() async throws {
        let note = try event(after: 0)
        _ = await publish(note)
        let takeDown = try deletion(of: [note.id], kinds: [.textNote], after: 10)

        #expect(await publish(takeDown) == .accepted(RelayReason("")))
        #expect(await relay.storedEvents == [takeDown])
        #expect(await publish(note) == .refused(RelayReason("deleted: user requested deletion")))
        #expect(await relay.storedEvents == [takeDown])
    }

    @Test func aDeletionByIDOfAnotherAuthorsEventTakesNothingDown() async throws {
        let bobs = try event("bob's", by: bob, after: 0)
        _ = await publish(bobs)
        let takeDown = try deletion(of: [bobs.id], kinds: [.textNote], after: 10)

        #expect(await publish(takeDown) == .accepted(RelayReason("")))
        #expect(await relay.storedEvents == [takeDown, bobs])
        #expect(await publish(bobs) == .accepted(RelayReason("duplicate: have this event")))
    }

    @Test func aDeletionByIDThatComesFirstKeepsTheEventOut() async throws {
        let note = try event(after: 0)
        _ = await publish(try deletion(of: [note.id], kinds: [.textNote], after: 10))

        #expect(await publish(note) == .refused(RelayReason("deleted: user requested deletion")))
    }

    @Test func aDeletionByAddressTakesDownTheVersionsUpToItsDateAndTakesNewerOnes() async throws {
        let first = try listing("bike", "first", after: 0)
        let address = try #require(first.address)
        _ = await publish(first)
        let takeDown = try deletion(addresses: [address], after: 10)

        #expect(await publish(takeDown) == .accepted(RelayReason("")))
        #expect(await relay.storedEvents == [takeDown])
        let deleted = RelayReason("deleted: user requested deletion")
        #expect(await publish(try listing("bike", "older", after: 5)) == .refused(deleted))
        #expect(await publish(try listing("bike", "same date", after: 10)) == .refused(deleted))
        let newer = try listing("bike", "newer", after: 20)
        #expect(await publish(newer) == .accepted(RelayReason("")))
        #expect(await relay.storedEvents == [newer, takeDown])
    }

    @Test func aDeletionOfADeletionByIDIsRefused() async throws {
        let note = try event(after: 0)
        let first = try deletion(of: [note.id], kinds: [.textNote], after: 10)
        _ = await publish(first)
        let unsigned = UnsignedEvent(
            author: alice.publicKey,
            kind: .deletion,
            tags: [.event(first.id), .kind(.textNote)],
            content: "",
            createdAt: clock.startDate.addingTimeInterval(20)
        )

        let outcome = await publish(try unsigned.signed(with: alice))

        #expect(outcome == .refused(RelayReason("invalid: a deletion can't delete a deletion")))
        #expect(await relay.storedEvents == [first])
    }

    @Test func aRelayThatAsksNeitherOperatorCheckTakesADeletionWithNoKindOrAnotherAuthorsAddress() async throws {
        let rules = InMemoryRelay.DeletionRules(requiresKinds: false, refusesOtherAuthorsAddresses: false)
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date }, deletionRules: rules)
        let note = try event(after: 0)
        let bobs = try listing("bike", by: bob, after: 0)
        for event in [note, bobs] {
            _ = await relay.publish(event, plan: PublishPlan())
        }
        let noKind = try UnsignedEvent(
            author: alice.publicKey,
            kind: .deletion,
            tags: [.event(note.id)],
            content: "",
            createdAt: clock.startDate.addingTimeInterval(10)
        ).signed(with: alice)
        let bobsAddress = try #require(bobs.address)
        let othersAddress = try UnsignedEvent(
            author: alice.publicKey,
            kind: .deletion,
            tags: [.address(bobsAddress), .kind(.classifiedListing)],
            content: "",
            createdAt: clock.startDate.addingTimeInterval(20)
        ).signed(with: alice)

        let taken = PublishOutcome.accepted(RelayReason(""))
        #expect(await relay.publish(noKind, plan: PublishPlan()).outcomes[relayURL] == taken)
        #expect(await relay.publish(othersAddress, plan: PublishPlan()).outcomes[relayURL] == taken)
        #expect(await relay.storedEvents == [othersAddress, noKind, bobs])
        let again = await relay.publish(note, plan: PublishPlan()).verdict
        #expect(again == .refused(RelayReason("deleted: user requested deletion")))
    }

    @Test func anOlderVersionAndADeletedEventAreRefusedForGood() async throws {
        let note = try event(after: 0)
        let second = try bookmarks("second", after: 10)
        for event in [note, second, try deletion(of: [note.id], kinds: [.textNote], after: 10)] {
            _ = await publish(event)
        }

        let older = await relay.publish(try bookmarks("first", after: 0), plan: PublishPlan()).verdict
        let deleted = await relay.publish(note, plan: PublishPlan()).verdict

        #expect(older == .refused(RelayReason("replaced: have newer event")))
        #expect(deleted == .refused(RelayReason("deleted: user requested deletion")))
    }

    // MARK: The deletions vectors

    /// A deletions case's input: what its author asks to delete.
    struct DeletionInput: Decodable, Sendable {
        let addresses: [String]
        let author: String
        let createdAt: Int
        let ids: [String]
        let kinds: [Int]
        let reason: String
    }

    /// A deletions case's expectation: the request, with what it names, or a refusal.
    struct DeletionExpect: Decodable, Sendable {
        let event: UnsignedEvent?
        let refused: Bool?
    }

    /// The key the deletions vectors' requests are made by.
    static let deletionAuthor = PrivateKey(testSeed: "deletion-author")

    @Test func theRequestsTheDeletionsVectorsMakeAreTakenAndTakeTheirAddressesDown() async throws {
        let cases = try CommittedVectors.cases(
            of: "deletions",
            as: CommittedVectors.Case<DeletionInput, DeletionExpect>.self
        )
        for vector in cases {
            guard let request = vector.expect.event else { continue }
            let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
            let key = Self.deletionAuthor
            #expect(vector.input.author == key.publicKey.hexEncodedString(), "\(vector.name)")
            let addresses = vector.input.addresses.compactMap(Event.Address.init(tagValue:))
            for address in addresses {
                let tags: [Event.Tag] = address.kind.isAddressable ? [.identifier(address.identifier)] : []
                let earlier = request.createdAt.addingTimeInterval(-60)
                let version = try UnsignedEvent(
                    author: key.publicKey, kind: address.kind, tags: tags, content: "", createdAt: earlier
                ).signed(with: key)
                _ = await relay.publish(version, plan: PublishPlan())
            }

            let signed = try request.signed(with: key)
            let answer = await relay.publish(signed, plan: PublishPlan()).outcomes[relayURL]

            #expect(answer == .accepted(RelayReason("")), "\(vector.name)")
            #expect(await relay.storedEvents == [signed], "\(vector.name)")
        }
    }

    @Test func theRequestsTheDeletionsVectorsRefuseAreRefusedAsInvalid() async throws {
        let cases = try CommittedVectors.cases(
            of: "deletions",
            as: CommittedVectors.Case<DeletionInput, DeletionExpect>.self
        )
        let refused = cases.filter { $0.expect.refused == true }
        #expect(refused.count == 5)
        for vector in refused {
            let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
            let input = vector.input
            let tags = try input.ids.map { Event.Tag.event(try Event.ID(hexEncoded: $0)) }
                + input.addresses.map { Event.Tag("a", [$0]) }
                + input.kinds.map { Event.Tag("k", [String($0)]) }
            let request = try UnsignedEvent(
                author: Self.deletionAuthor.publicKey,
                kind: .deletion,
                tags: tags,
                content: input.reason,
                createdAt: Date(timeIntervalSince1970: TimeInterval(input.createdAt))
            ).signed(with: Self.deletionAuthor)

            let answer = await relay.publish(request, plan: PublishPlan()).outcomes[relayURL]

            guard case .refused(let reason)? = answer else {
                Issue.record("\(vector.name) wasn't refused: \(String(describing: answer))")
                continue
            }
            #expect(reason.code == .invalid, "\(vector.name)")
            #expect(await relay.storedEvents.isEmpty, "\(vector.name)")
        }
    }
}
