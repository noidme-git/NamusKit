import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

@Suite struct PeerTableTests {
    let alice = Identity().publicIdentity
    let mallory = Identity().publicIdentity
    let first = Data(repeating: 1, count: PeerID.nonceLength)
    let second = Data(repeating: 2, count: PeerID.nonceLength)
    let link = Mesh.LinkID.random()
    let otherLink = Mesh.LinkID.random()

    func makeTable(capacity: Int = 256) -> PeerTable {
        PeerTable(capacity: capacity, retiredIDLifetime: .seconds(60), hopCountLifetime: .seconds(60))
    }

    func accept(
        _ identity: PublicIdentity,
        into table: inout PeerTable,
        nonce: Data,
        announcement: String = "",
        hopCount: Int = 1,
        timestamp: UInt64,
        over ingress: Mesh.LinkID? = nil,
        openLinkCount: Int = 1,
        protecting protected: Set<Fingerprint> = [],
        at now: Duration = .zero
    ) -> PeerTable.Outcome {
        table.accept(
            AnnounceContent(identity: identity, nonce: nonce, announcement: Data(announcement.utf8)),
            timestamp: timestamp,
            route: PeerTable.Route(link: ingress ?? link, hopCount: hopCount),
            neighborhood: PeerTable.Neighborhood(openLinkCount: openLinkCount, protected: protected),
            at: now
        )
    }

    func peerID(_ identity: PublicIdentity, _ nonce: Data) -> PeerID {
        PeerID(verifyingKey: identity.verifyingKey, nonce: nonce)
    }

    @Test func aNewIdentityIsAddedAndHeardAgainUnchanged() {
        var table = makeTable()
        let outcome1 = accept(alice, into: &table, nonce: first, timestamp: 100)
        #expect(outcome1 == .added)
        let outcome2 = accept(alice, into: &table, nonce: first, timestamp: 200)
        #expect(outcome2 == .unchanged)
        let outcome3 = accept(alice, into: &table, nonce: first, announcement: "Alice", timestamp: 300)
        #expect(outcome3 == .changed)
        #expect(table.record(for: alice.fingerprint)?.announcement == Data("Alice".utf8))
        #expect(table.fingerprint(holding: peerID(alice, first), at: .zero) == alice.fingerprint)
    }

    @Test func theFewestHopsSeenLatelyStandAgainstLongerRoutes() {
        var table = makeTable()
        _ = accept(alice, into: &table, nonce: first, hopCount: 2, timestamp: 100)
        let longer = accept(alice, into: &table, nonce: first, hopCount: 3, timestamp: 200, at: .seconds(15))
        #expect(longer == .unchanged, "a copy that raced along a longer route")
        #expect(table.record(for: alice.fingerprint)?.hopCount == 2)
        let shorter = accept(alice, into: &table, nonce: first, hopCount: 2, timestamp: 300, at: .seconds(30))
        #expect(shorter == .unchanged)
        let stillLonger = accept(alice, into: &table, nonce: first, hopCount: 3, timestamp: 400, at: .seconds(89))
        #expect(stillLonger == .unchanged, "the route as short was seen at 30 s")
        let moved = accept(alice, into: &table, nonce: first, hopCount: 3, timestamp: 500, at: .seconds(90))
        #expect(moved == .changed, "no route as short for a lifetime: the peer moved away")
        #expect(table.record(for: alice.fingerprint)?.hopCount == 3)
        let closer = accept(alice, into: &table, nonce: first, hopCount: 1, timestamp: 600, at: .seconds(91))
        #expect(closer == .changed)
    }

    @Test func anOlderAnnounceIsStale() {
        var table = makeTable()
        let outcome1 = accept(alice, into: &table, nonce: first, announcement: "new", timestamp: 200)
        #expect(outcome1 == .added)
        let outcome2 = accept(alice, into: &table, nonce: first, announcement: "old", timestamp: 100)
        #expect(outcome2 == .stale)
        #expect(table.record(for: alice.fingerprint)?.announcement == Data("new".utf8))
    }

    @Test func anOldAnnounceCannotMoveAPeerBackToAnIDItLeft() {
        var table = makeTable()
        let outcome1 = accept(alice, into: &table, nonce: first, timestamp: 100)
        #expect(outcome1 == .added)
        let outcome2 = accept(alice, into: &table, nonce: second, timestamp: 200)
        #expect(outcome2 == .unchanged)
        let outcome3 = accept(alice, into: &table, nonce: first, timestamp: 150)
        #expect(outcome3 == .stale)
        let outcome4 = accept(alice, into: &table, nonce: first, timestamp: 200)
        #expect(outcome4 == .stale, "a tie can't move the ID either")
        #expect(table.record(for: alice.fingerprint)?.peerID == peerID(alice, second))
    }

    @Test func anIDAPeerLeftStaysItsOwnForAWhile() {
        var table = makeTable()
        _ = accept(alice, into: &table, nonce: first, timestamp: 100)
        _ = accept(alice, into: &table, nonce: second, timestamp: 200, at: .seconds(10))
        #expect(table.fingerprint(holding: peerID(alice, first), at: .seconds(69)) == alice.fingerprint)
        #expect(table.fingerprint(holding: peerID(alice, first), at: .seconds(70)) == nil)
        #expect(table.fingerprint(holding: peerID(alice, second), at: .seconds(70)) == alice.fingerprint)
    }

    @Test func aRemovedPeerKeepsItsIDForAWhileAndCanComeBack() {
        var table = makeTable()
        _ = accept(alice, into: &table, nonce: first, timestamp: 100)
        table.remove(alice.fingerprint, at: .seconds(5))
        #expect(table.record(for: alice.fingerprint) == nil)
        #expect(table.fingerprint(holding: peerID(alice, first), at: .seconds(6)) == alice.fingerprint)
        let outcome = accept(alice, into: &table, nonce: first, timestamp: 200, at: .seconds(6))
        #expect(outcome == .added)
    }

    @Test func aFullTableMakesRoomOnTheLinkHoldingTheMostButNeverTakesAProtectedPeer() {
        var table = makeTable(capacity: 4)
        let neighbour = Identity().publicIdentity
        let older = Identity().publicIdentity
        let newer = Identity().publicIdentity
        let beyondOther = Identity().publicIdentity
        _ = accept(neighbour, into: &table, nonce: first, hopCount: 1, timestamp: 100, at: .seconds(0))
        _ = accept(older, into: &table, nonce: first, hopCount: 1, timestamp: 100, at: .seconds(1))
        _ = accept(newer, into: &table, nonce: first, hopCount: 1, timestamp: 100, at: .seconds(2))
        _ = accept(beyondOther, into: &table, nonce: first, hopCount: 2, timestamp: 1, over: otherLink, at: .seconds(3))
        let outcome = accept(
            alice,
            into: &table,
            nonce: first,
            hopCount: 5,
            timestamp: 100,
            over: otherLink,
            openLinkCount: 2,
            protecting: [neighbour.fingerprint],
            at: .seconds(4)
        )
        #expect(outcome == .added, "the other link holds one peer, below its share of two")
        #expect(table.records.count == 4)
        #expect(table.record(for: neighbour.fingerprint) != nil, "linked directly, though heard longest ago")
        #expect(table.record(for: older.fingerprint) == nil, "heard longest ago on the link holding the most")
        #expect(table.record(for: newer.fingerprint) != nil)
        #expect(table.record(for: beyondOther.fingerprint) != nil)
    }

    @Test func aFullTableRefusesAPeerWhoseLinkHoldsItsShare() {
        var table = makeTable(capacity: 4)
        for index in 0 ..< 3 {
            let peer = Identity().publicIdentity
            _ = accept(peer, into: &table, nonce: first, timestamp: 100, at: .seconds(Int64(index)))
        }
        _ = accept(mallory, into: &table, nonce: first, hopCount: 3, timestamp: 1, over: otherLink, at: .seconds(3))
        let crowded = accept(alice, into: &table, nonce: first, timestamp: 100, openLinkCount: 2, at: .seconds(4))
        #expect(crowded == .refused, "its link holds three, above its share of two")
        let elsewhere = accept(
            alice,
            into: &table,
            nonce: first,
            hopCount: 4,
            timestamp: 100,
            over: otherLink,
            openLinkCount: 2,
            at: .seconds(4)
        )
        #expect(elsewhere == .added, "the same peer by a route with room, however far")
        #expect(table.record(for: mallory.fingerprint) != nil)
    }

    @Test func amongPeersHeardAsLatelyTheFarthestMakesRoom() {
        var table = makeTable(capacity: 3)
        let oneHop = Identity().publicIdentity
        let threeHops = Identity().publicIdentity
        _ = accept(oneHop, into: &table, nonce: first, hopCount: 1, timestamp: 100)
        _ = accept(threeHops, into: &table, nonce: first, hopCount: 3, timestamp: 100)
        _ = accept(mallory, into: &table, nonce: first, hopCount: 2, timestamp: 100)
        let outcome = accept(alice, into: &table, nonce: first, timestamp: 100, over: otherLink, openLinkCount: 2)
        #expect(outcome == .added)
        #expect(table.record(for: threeHops.fingerprint) == nil)
        #expect(table.record(for: oneHop.fingerprint) != nil)
        #expect(table.record(for: mallory.fingerprint) != nil)
    }

    @Test func aPeerCountsAgainstTheLinkItsShortestRouteCameOver() {
        var table = makeTable(capacity: 256)
        _ = accept(alice, into: &table, nonce: first, hopCount: 3, timestamp: 100)
        _ = accept(alice, into: &table, nonce: first, hopCount: 2, timestamp: 200, over: otherLink)
        #expect(table.record(for: alice.fingerprint)?.ingress == otherLink)
        _ = accept(alice, into: &table, nonce: first, hopCount: 3, timestamp: 300)
        #expect(table.record(for: alice.fingerprint)?.ingress == otherLink, "a longer route doesn't move it")
    }
}
