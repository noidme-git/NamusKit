import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// How the peer table shares its room among the neighbours announces come through once it's full.
extension PeerTableTests {
    @Test func aFullTableMakesRoomOnTheNeighbourHoldingTheMostButNeverTakesAPeerLinkedDirectly() {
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
            links: [link: neighbour.fingerprint, otherLink: nil],
            at: .seconds(4)
        )
        #expect(outcome == .added, "the other link's neighbour holds one peer, below its share of two")
        #expect(table.records.count == 4)
        #expect(table.record(for: neighbour.fingerprint) != nil, "linked directly, though heard longest ago")
        #expect(table.record(for: older.fingerprint) == nil, "heard longest ago on the link holding the most")
        #expect(table.record(for: newer.fingerprint) != nil)
        #expect(table.record(for: beyondOther.fingerprint) != nil)
    }

    @Test func aFullTableRefusesAPeerWhoseNeighbourHoldsItsShare() {
        var table = makeTable(capacity: 4)
        for index in 0 ..< 3 {
            let peer = Identity().publicIdentity
            _ = accept(peer, into: &table, nonce: first, timestamp: 100, at: .seconds(Int64(index)))
        }
        _ = accept(mallory, into: &table, nonce: first, hopCount: 3, timestamp: 1, over: otherLink, at: .seconds(3))
        let crowded = accept(alice, into: &table, nonce: first, timestamp: 100, links: twoLinks, at: .seconds(4))
        #expect(crowded == .refused, "its neighbour holds three, above its share of two")
        let elsewhere = accept(
            alice,
            into: &table,
            nonce: first,
            hopCount: 4,
            timestamp: 100,
            over: otherLink,
            links: twoLinks,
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
        let outcome = accept(alice, into: &table, nonce: first, timestamp: 100, over: otherLink, links: twoLinks)
        #expect(outcome == .added)
        #expect(table.record(for: threeHops.fingerprint) == nil)
        #expect(table.record(for: oneHop.fingerprint) != nil)
        #expect(table.record(for: mallory.fingerprint) != nil)
    }

    @Test func aDeviceLinkedTwiceHoldsOneShare() {
        var table = makeTable(capacity: 6)
        let (malloryFirst, mallorySecond) = (Mesh.LinkID.random(), Mesh.LinkID.random())
        let carolLink = Mesh.LinkID.random()
        let carol = Identity().fingerprint
        // Mallory proved itself on both its links, once in each Bluetooth role: two neighbours, so a share of three.
        let links: [Mesh.LinkID: Fingerprint?] = [
            malloryFirst: mallory.fingerprint,
            mallorySecond: mallory.fingerprint,
            carolLink: carol
        ]
        var sybils: [PublicIdentity] = []
        let ingresses = [malloryFirst, malloryFirst, malloryFirst, carolLink, carolLink, mallorySecond]
        for (index, ingress) in ingresses.enumerated() {
            let peer = Identity().publicIdentity
            if ingress != carolLink {
                sybils.append(peer)
            }
            let outcome = accept(
                peer,
                into: &table,
                nonce: first,
                hopCount: 2,
                timestamp: 100,
                over: ingress,
                links: links,
                at: .seconds(Int64(index))
            )
            #expect(outcome == .added)
        }
        let refused = accept(
            Identity().publicIdentity,
            into: &table,
            nonce: first,
            timestamp: 100,
            over: mallorySecond,
            links: links,
            at: .seconds(6)
        )
        #expect(refused == .refused, "Mallory holds four over its two links, above its one share of three")
        let added = accept(
            alice,
            into: &table,
            nonce: first,
            timestamp: 100,
            over: carolLink,
            links: links,
            at: .seconds(7)
        )
        #expect(added == .added, "Carol holds two, below her share")
        #expect(table.record(for: sybils[0].fingerprint) == nil, "Mallory's peer heard longest ago made room")
        #expect(sybils.dropFirst().allSatisfy { table.record(for: $0.fingerprint) != nil })
    }

    /// Nothing tells two links to one device from links to two devices but the identities they prove, and identities
    /// cost nothing: a device that proves another identity on its second link, or none, holds a share on each.
    @Test(arguments: [true, false])
    func aDeviceProvingAnotherIdentityOrNoneOnItsSecondLinkHoldsTwoShares(provesSecondIdentity: Bool) {
        var table = makeTable(capacity: 6)
        let (malloryFirst, mallorySecond) = (Mesh.LinkID.random(), Mesh.LinkID.random())
        let carolLink = Mesh.LinkID.random()
        let secondProof: Fingerprint? = provesSecondIdentity ? Identity().fingerprint : nil
        // Three neighbours, so a share of two.
        let links: [Mesh.LinkID: Fingerprint?] = [
            malloryFirst: mallory.fingerprint,
            mallorySecond: secondProof,
            carolLink: Identity().fingerprint
        ]
        let ingresses = [carolLink, carolLink, carolLink, carolLink, malloryFirst, mallorySecond]
            + [malloryFirst, mallorySecond, malloryFirst, mallorySecond]
        var outcomes: [PeerTable.Outcome] = []
        for (index, ingress) in ingresses.enumerated() {
            outcomes.append(accept(
                Identity().publicIdentity,
                into: &table,
                nonce: first,
                hopCount: 2,
                timestamp: 100,
                over: ingress,
                links: links,
                at: .seconds(Int64(index))
            ))
        }
        #expect(outcomes == Array(repeating: PeerTable.Outcome.added, count: 8) + [.refused, .refused])
        let mallorys = table.records.values.filter { [malloryFirst, mallorySecond].contains($0.ingress) }
        let carols = table.records.values.filter { $0.ingress == carolLink }
        #expect(mallorys.count == 4, "a share on each link, where proving one identity on both would give one of three")
        #expect(carols.count == 2, "Carol's peers made room until she held no more than each of Mallory's links")
        #expect(carols.allSatisfy { $0.lastHeard >= .seconds(2) }, "hers heard longest ago went")
    }
}
