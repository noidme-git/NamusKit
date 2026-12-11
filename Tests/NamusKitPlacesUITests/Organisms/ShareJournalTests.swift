import Foundation
import NamusKitCore
import NamusKitPlaces
import Testing
@testable import NamusKitPlacesUI

@Suite("The journal of shares on")
struct ShareJournalTests {
    let store = InMemoryKeyValueStore()
    let key = "shares"

    func share(_ recipient: String, startingAt seconds: TimeInterval = 0) -> SavedShare {
        SavedShare(
            id: UUID(),
            recipient: recipient,
            precision: .district,
            startDate: Date(timeIntervalSince1970: 1_767_225_600 + seconds),
            endDate: Date(timeIntervalSince1970: 1_767_229_200),
            nextSequence: 0
        )
    }

    @Test("Saved shares read back in a new journal, oldest first")
    func persists() {
        let first = share("a")
        let second = share("b", startingAt: 10)
        let journal = ShareJournal(store: store, key: key, log: .disabled)
        journal.save(second)
        journal.save(first)
        #expect(ShareJournal(store: store, key: key, log: .disabled).load() == [first, second])
    }

    @Test("The next sequence only moves forward, and only for a share saved")
    func sequences() {
        let saved = share("a")
        let journal = ShareJournal(store: store, key: key, log: .disabled)
        journal.save(saved)
        journal.recordNextSequence(4, for: saved.id)
        journal.recordNextSequence(2, for: saved.id)
        journal.recordNextSequence(9, for: UUID())
        #expect(journal.load().map(\.nextSequence) == [4])
    }

    @Test("Removing the last share removes the key")
    func removes() {
        let saved = share("a")
        let journal = ShareJournal(store: store, key: key, log: .disabled)
        journal.save(saved)
        #expect(store.load(key) != nil)
        journal.remove(saved.id)
        #expect(store.load(key) == nil)
        #expect(journal.load().isEmpty)
    }

    @Test("A share's relay notes the next sequence number every few updates, not at each")
    func relayNotesSequenceEveryFew() async throws {
        let saved = share("a")
        let journal = ShareJournal(store: store, key: key, log: .disabled)
        journal.save(saved)
        let relay = ShareRelay(
            shareID: saved.id,
            recipient: "a",
            nextSequence: 0,
            sender: RecordingSender(),
            journal: journal,
            log: .disabled
        )
        let reserve = SavedShares.sequenceReserve
        func send(_ sequence: Int) async throws {
            let content = LocationShare.Content.location(location(Spot.home, at: saved.startDate))
            try await relay.send(LocationShare.Update(
                sequence: sequence,
                content: content,
                endDate: saved.endDate,
                date: saved.startDate
            ))
        }
        for sequence in 0..<(reserve - 1) {
            try await send(sequence)
        }
        #expect(ShareJournal(store: store, key: key, log: .disabled).load().map(\.nextSequence) == [0])
        try await send(reserve - 1)
        #expect(ShareJournal(store: store, key: key, log: .disabled).load().map(\.nextSequence) == [reserve])
        #expect(relay.nextSequence == reserve)
    }
}
