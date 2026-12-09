import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

struct HistoryTests {
    let creator = Identity()

    @Test("A history starts only from a creation its creator signed")
    func startsFromASignedCreation() throws {
        let creation = try Records.creation(by: creator)
        #expect(try History(genesis: creation).order == [creation.id])

        let other = Identity()
        var forged = creation.bytes
        let otherSignature = try other.signingKey.signature(for: creation.signedBytes)
        forged.replaceSubrange(1 ..< 65, with: otherSignature.rawRepresentation)
        #expect(throws: GroupsError.authenticationFailed) { try History(genesis: try RecordFormat.decode(forged)) }

        let notACreation = try Records.make(.leave, by: creator, after: [creation], at: 2_000)
        #expect(throws: GroupsError.authenticationFailed) { try History(genesis: notACreation) }
    }

    @Test("A record waits for its parents and joins when they arrive")
    func waitsForParents() throws {
        let creation = try Records.creation(by: creator)
        let first = try Records.make(.rename("A"), by: creator, after: [creation], at: 2_000)
        let second = try Records.make(.rename("B"), by: creator, after: [first], at: 3_000)
        var history = try History(genesis: creation)

        let joinedEarly = history.insert([second], waitingLimit: .records(10))
        #expect(joinedEarly.isEmpty)
        #expect(history.pending.map(\.id) == [second.id])
        #expect(history.contains(second.id))

        let joined = history.insert([first], waitingLimit: .records(10))
        #expect(Set(joined) == [first.id, second.id])
        #expect(history.pending.isEmpty)
        #expect(history.order == [creation.id, first.id, second.id])
    }

    @Test("A record by someone no record names waits until the record that adds them arrives")
    func waitsForItsAuthor() throws {
        let newcomer = Identity()
        let creation = try Records.creation(by: creator)
        let addition = try Records.make(
            .add(newcomer.publicIdentity, .member),
            by: creator,
            after: [creation],
            at: 2_000
        )
        let leave = try Records.make(.leave, by: newcomer, after: [addition], at: 3_000)
        var history = try History(genesis: creation)

        history.insert([leave], waitingLimit: .records(10))
        #expect(history[leave.id] == nil)

        history.insert([addition], waitingLimit: .records(10))
        #expect(history[leave.id] != nil)
        #expect(history.identity(of: newcomer.fingerprint) == newcomer.publicIdentity)
    }

    @Test("A record whose signature doesn't check out is dropped")
    func dropsForgedRecords() throws {
        let impostor = Identity()
        let creation = try Records.creation(by: creator)
        let genuine = try Records.make(.rename("A"), by: creator, after: [creation], at: 2_000)
        var forged = genuine.bytes
        let impostorSignature = try impostor.signingKey.signature(for: genuine.signedBytes)
        forged.replaceSubrange(1 ..< 65, with: impostorSignature.rawRepresentation)
        var history = try History(genesis: creation)

        let forgedRecord = try RecordFormat.decode(forged)
        let joinedForged = history.insert([forgedRecord], waitingLimit: .records(10))
        #expect(joinedForged.isEmpty)
        #expect(history.pending.isEmpty)
        let joinedGenuine = history.insert([genuine], waitingLimit: .records(10))
        #expect(joinedGenuine == [genuine.id])
    }

    @Test("Records of another group, and other creations, are skipped")
    func skipsOtherGroups() throws {
        let creation = try Records.creation(by: creator)
        let otherCreation = try Records.creation(by: creator, name: "Other", milliseconds: 1_001)
        let otherRecord = try Records.make(.rename("X"), by: creator, after: [otherCreation], at: 2_000)
        var history = try History(genesis: creation)

        let joined = history.insert([otherCreation, otherRecord, creation], waitingLimit: .records(10))
        #expect(joined.isEmpty)
        #expect(history.pending.isEmpty)
        #expect(history.order == [creation.id])
    }

    @Test("Parents come before children, whatever dates the children claim")
    func parentsComeFirst() throws {
        let creation = try Records.creation(by: creator, milliseconds: 5_000)
        let child = try Records.make(.rename("A"), by: creator, after: [creation], at: 1_000)
        let grandchild = try Records.make(.rename("B"), by: creator, after: [child], at: 500)

        #expect(try history(of: [creation, grandchild, child]).order == [creation.id, child.id, grandchild.id])
    }

    @Test("Records made at the same time go by date, then author, then identifier")
    func concurrentRecordsGoByDateAuthorAndIdentifier() throws {
        let admin = newMember(.admin)
        let creation = try Records.creation(by: creator, others: [admin.member])
        let late = try Records.make(.rename("Late"), by: creator, after: [creation], at: 3_000)
        let early = try Records.make(.rename("Early"), by: admin.identity, after: [creation], at: 2_000)
        let tieByCreator = try Records.make(.rename("C"), by: creator, after: [creation], at: 4_000)
        let tieByAdmin = try Records.make(.rename("D"), by: admin.identity, after: [creation], at: 4_000)
        let tiesByAuthor = [tieByCreator, tieByAdmin].sorted { $0.author < $1.author }.map(\.id)
        let sameAuthorA = try Records.make(.rename("E"), by: creator, after: [creation], at: 5_000)
        let sameAuthorB = try Records.make(.rename("F"), by: creator, after: [creation], at: 5_000)
        let tiesByID = [sameAuthorA.id, sameAuthorB.id].sorted()

        let order = try history(of: [creation, sameAuthorB, tieByAdmin, late, sameAuthorA, early, tieByCreator]).order

        #expect(order == [creation.id, early.id, late.id] + tiesByAuthor + tiesByID)
    }

    @Test("Every order of arrival gives the same history order")
    func orderDoesNotDependOnArrival() throws {
        let admin = newMember(.admin)
        let creation = try Records.creation(by: creator, others: [admin.member])
        let rename = try Records.make(.rename("A"), by: creator, after: [creation], at: 2_000)
        let concurrent = try Records.make(.rename("B"), by: admin.identity, after: [creation], at: 1_500)
        let merge = try Records.make(.rename("C"), by: creator, after: [rename, concurrent], at: 2_500)
        let after = try Records.make(.rename("D"), by: admin.identity, after: [merge], at: 2_600)
        let records = [rename, concurrent, merge, after]
        let expected = try history(of: [creation] + records).order

        for permutation in permutations(of: records) {
            #expect(try history(of: [creation] + permutation).order == expected)
        }
    }

    @Test("At most the given number of records wait: those that waited first stay, and newcomers past it go")
    func boundsWaitingRecords() throws {
        let creation = try Records.creation(by: creator)
        let missing = try Records.make(.rename("Missing"), by: creator, after: [creation], at: 2_000)
        let orphans = try (0 ..< 5).map { index in
            try Records.make(.rename("\(index)"), by: creator, after: [missing], at: 3_000 + Int64(index))
        }
        var history = try History(genesis: creation)

        history.insert(orphans.prefix(3), waitingLimit: .records(3))
        history.insert(orphans.suffix(2), waitingLimit: .records(3))

        #expect(history.pending.map(\.id) == orphans.prefix(3).map(\.id))
    }

    @Test("Waiting records stay within a byte budget too")
    func boundsWaitingBytes() throws {
        let creation = try Records.creation(by: creator)
        let missing = try Records.make(.rename("Missing"), by: creator, after: [creation], at: 2_000)
        let orphans = try (0 ..< 3).map { index in
            try Records.make(.rename("\(index)"), by: creator, after: [missing], at: 3_000 + Int64(index))
        }
        let budget = orphans[0].bytes.count + orphans[1].bytes.count
        var history = try History(genesis: creation)

        history.insert(orphans, waitingLimit: WaitingLimit(count: 100, byteCount: budget))

        #expect(history.pending.map(\.id) == orphans.prefix(2).map(\.id))
    }

    @Test("A waiting record whose author is known is checked on arrival, so a forged one never waits")
    func checksWaitingRecordsOnArrival() throws {
        let creation = try Records.creation(by: creator)
        let missing = try Records.make(.rename("Missing"), by: creator, after: [creation], at: 2_000)
        let genuine = try Records.make(.rename("Genuine"), by: creator, after: [missing], at: 3_000)
        var forgedBytes = genuine.bytes
        forgedBytes[forgedBytes.startIndex + 1] ^= 0x01
        let forged = try RecordFormat.decode(forgedBytes)
        var history = try History(genesis: creation)

        history.insert([forged, genuine], waitingLimit: .records(10))

        #expect(history.pending.map(\.id) == [genuine.id])
    }

    @Test("A record's rotation depth counts the rotations on the longest path to it")
    func countsRotationDepths() throws {
        let admin = newMember(.admin)
        let creation = try Records.creation(by: creator, others: [admin.member])
        let first = try Records.rotation(by: creator, after: [creation], epoch: 1, at: 2_000)
        let second = try Records.rotation(by: creator, after: [first], epoch: 2, at: 3_000)
        let concurrent = try Records.rotation(by: admin.identity, after: [creation], epoch: 1, at: 2_500)
        let merge = try Records.make(.rename("M"), by: creator, after: [second, concurrent], at: 4_000)
        var graph = try history(of: [creation, first, second, concurrent, merge])

        #expect(graph.rotationDepths[creation.id] == 0)
        #expect(graph.rotationDepths[first.id] == 1)
        #expect(graph.rotationDepths[second.id] == 2)
        #expect(graph.rotationDepths[concurrent.id] == 1)
        #expect(graph.rotationDepths[merge.id] == 2)
        #expect(graph.heads == [merge.id])
        #expect(graph.nextEpoch == 3)

        let lone = try Records.make(.rename("L"), by: admin.identity, after: [concurrent], at: 4_100)
        graph.insert([lone], waitingLimit: .records(10))
        #expect(Set(graph.heads) == [merge.id, lone.id])
        #expect(graph.ancestors(of: merge.id) == [creation.id, first.id, second.id, concurrent.id])
        #expect(graph.descendants(of: concurrent.id) == [merge.id, lone.id])
    }
}

/// Every order of `elements`.
func permutations<Element>(of elements: [Element]) -> [[Element]] {
    guard elements.count > 1 else { return [elements] }
    return elements.indices.flatMap { index in
        var rest = elements
        let first = rest.remove(at: index)
        return permutations(of: rest).map { [first] + $0 }
    }
}
