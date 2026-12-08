import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

@Suite struct PeerTableTests {
    let alice = Identity().publicIdentity
    let mallory = Identity().publicIdentity
    let first = PeerID(rawValue: 1)
    let second = PeerID(rawValue: 2)

    func accept(
        _ identity: PublicIdentity,
        into table: inout PeerTable,
        as peerID: PeerID,
        announcement: String = "",
        hopCount: Int = 1,
        timestamp: UInt64,
        at now: Duration = .zero
    ) -> PeerTable.Outcome {
        table.accept(
            AnnounceContent(identity: identity, announcement: Data(announcement.utf8)),
            from: peerID,
            hopCount: hopCount,
            timestamp: timestamp,
            at: now
        )
    }

    @Test func aNewIdentityIsAddedAndHeardAgainUnchanged() {
        var table = PeerTable(retiredIDLifetime: .seconds(60))
        let outcome1 = accept(alice, into: &table, as: first, timestamp: 100)
        #expect(outcome1 == .added)
        let outcome2 = accept(alice, into: &table, as: first, timestamp: 200)
        #expect(outcome2 == .unchanged)
        let outcome3 = accept(alice, into: &table, as: first, announcement: "Alice", timestamp: 300)
        #expect(outcome3 == .changed)
        let outcome4 = accept(alice, into: &table, as: first, announcement: "Alice", hopCount: 3, timestamp: 400)
        #expect(outcome4 == .changed)
        #expect(table.record(for: alice.fingerprint)?.announcement == Data("Alice".utf8))
        #expect(table.fingerprint(holding: first, at: .zero) == alice.fingerprint)
    }

    @Test func anOlderAnnounceIsStale() {
        var table = PeerTable(retiredIDLifetime: .seconds(60))
        let outcome1 = accept(alice, into: &table, as: first, announcement: "new", timestamp: 200)
        #expect(outcome1 == .added)
        let outcome2 = accept(alice, into: &table, as: first, announcement: "old", timestamp: 100)
        #expect(outcome2 == .stale)
        #expect(table.record(for: alice.fingerprint)?.announcement == Data("new".utf8))
    }

    @Test func anOldAnnounceCannotMoveAPeerBackToAnIDItLeft() {
        var table = PeerTable(retiredIDLifetime: .seconds(60))
        let outcome1 = accept(alice, into: &table, as: first, timestamp: 100)
        #expect(outcome1 == .added)
        let outcome2 = accept(alice, into: &table, as: second, timestamp: 200)
        #expect(outcome2 == .unchanged)
        let outcome3 = accept(alice, into: &table, as: first, timestamp: 150)
        #expect(outcome3 == .stale)
        let outcome4 = accept(alice, into: &table, as: first, timestamp: 200)
        #expect(outcome4 == .stale, "a tie can't move the ID either")
        #expect(table.record(for: alice.fingerprint)?.peerID == second)
    }

    @Test func anIDAPeerLeftStaysItsOwnForAWhile() {
        var table = PeerTable(retiredIDLifetime: .seconds(60))
        _ = accept(alice, into: &table, as: first, timestamp: 100)
        _ = accept(alice, into: &table, as: second, timestamp: 200, at: .seconds(10))
        #expect(table.fingerprint(holding: first, at: .seconds(69)) == alice.fingerprint)
        let outcome1 = accept(mallory, into: &table, as: first, timestamp: 300, at: .seconds(69))
        #expect(outcome1 == .conflict)
        #expect(table.fingerprint(holding: first, at: .seconds(70)) == nil)
        let outcome2 = accept(mallory, into: &table, as: first, timestamp: 300, at: .seconds(70))
        #expect(outcome2 == .added)
    }

    @Test func anIDAnotherIdentityHoldsIsRefused() {
        var table = PeerTable(retiredIDLifetime: .seconds(60))
        _ = accept(alice, into: &table, as: first, timestamp: 100)
        let outcome = accept(mallory, into: &table, as: first, timestamp: 200)
        #expect(outcome == .conflict)
        #expect(table.fingerprint(holding: first, at: .zero) == alice.fingerprint)
        #expect(table.record(for: mallory.fingerprint) == nil)
    }

    @Test func aRemovedPeerKeepsItsIDForAWhileAndCanComeBack() {
        var table = PeerTable(retiredIDLifetime: .seconds(60))
        _ = accept(alice, into: &table, as: first, timestamp: 100)
        table.remove(alice.fingerprint, at: .seconds(5))
        #expect(table.record(for: alice.fingerprint) == nil)
        let outcome1 = accept(mallory, into: &table, as: first, timestamp: 200, at: .seconds(6))
        #expect(outcome1 == .conflict)
        let outcome2 = accept(alice, into: &table, as: first, timestamp: 200, at: .seconds(6))
        #expect(outcome2 == .added)
    }
}
