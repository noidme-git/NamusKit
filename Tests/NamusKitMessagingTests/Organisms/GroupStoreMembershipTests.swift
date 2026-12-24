import Foundation
import NamusKitCore
import NamusKitGroups
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

/// Group membership as NamusKitGroups' store keeps it, each group named by its identifier's lowercase hexadecimal.
@Suite(.timeLimit(.minutes(1)))
struct GroupStoreMembershipTests {
    private let ada = Identity()
    private let bob = Identity().publicIdentity
    private let cat = Identity().publicIdentity
    private let now = TestNow()
    private let store: GroupStore
    private let membership: GroupStoreMembership

    init() {
        store = GroupStore(identity: ada, files: InMemoryFileStore(), secrets: InMemorySecretStore(), now: now.closure)
        membership = GroupStoreMembership(store: store)
    }

    @Test func aGroupIsNamedByItsIdentifiersHexadecimal() async throws {
        let id = try await store.create(named: "Climbing", members: [bob]).state.id
        let group = id.hexEncodedString()

        let members = try #require(try await membership.members(of: group))

        #expect(Set(members) == [ada.publicIdentity, bob])
        #expect(try await membership.admitsMessage(from: bob.fingerprint, in: group))
        #expect(try await !membership.admitsMessage(from: cat.fingerprint, in: group))
    }

    @Test func aGroupNamedAnyOtherWayIsNotHeldHere() async throws {
        let group = try await store.create(named: "Climbing", members: [bob]).state.id.hexEncodedString()

        for name in ["team", group.uppercased(), String(group.dropLast(2))] {
            #expect(try await membership.members(of: name) == nil)
            #expect(try await !membership.admitsMessage(from: bob.fingerprint, in: name))
        }
    }

    @Test func updatesNameTheGroupsWhoseMembersChanged() async throws {
        var updates = try await membership.updates().makeAsyncIterator()
        let first = try await store.create(named: "Climbing", members: [bob]).state.id
        #expect(try await updates.expectNext() == [first.hexEncodedString()])
        let second = try await store.create(named: "Running", members: [bob]).state.id
        #expect(try await updates.expectNext() == [second.hexEncodedString()])

        _ = try await store.apply(.rename("Bouldering"), to: first)
        _ = try await store.apply(.add(cat), to: second)

        // The new name changed no one: the next word is of the group Cat joined.
        #expect(try await updates.expectNext() == [second.hexEncodedString()])
        try await store.remove(first)
        #expect(try await updates.expectNext() == [first.hexEncodedString()])
    }
}
