import Foundation
import NamusKitWire
import Testing
@testable import NamusKitSync

struct EntryFormatTests {
    /// The record of ``stableEntry()``, as this code writes it.
    static let golden = "02026d3103616e6102cafe02000104706f73740741dad2748000000002030141dad2748f0000000001"

    /// The record of ``stableEntry()`` without its replacement key, as version 1 wrote it before items had them.
    static let firstVersionGolden = "01026d3103616e6102cafe02000741dad2748000000002030141dad2748f0000000001"

    /// An entry with every field set to something other than its default.
    private func sampleEntry() -> Entry {
        var entry = Entry(
            item: Outbox.Item(
                id: "m1",
                destination: "ana",
                payload: Data([0xCA, 0xFE]),
                priority: .high,
                expirationDate: Date(timeIntervalSince1970: 1_800_086_400.5),
                replacementKey: "post"
            ),
            sequence: 300,
            addedAt: Date(timeIntervalSince1970: 1_800_000_000.25)
        )
        entry.state = .accepted
        entry.attempts = 4
        entry.heldSince = Date(timeIntervalSince1970: 1_800_000_060)
        entry.handedOverAt = Date(timeIntervalSince1970: 1_800_000_030)
        entry.isRedelivered = true
        entry.isResendRequested = true
        entry.isAddedBeforeLoading = true
        return entry
    }

    private func decodedEntry(_ data: Data) throws -> Entry {
        guard case .entry(let entry) = try EntryFormat.decode(data) else {
            Issue.record("Expected an entry")
            throw WireError.valueOutOfRange
        }
        return entry
    }

    @Test func anEntryComesBackAsItWasSaved() throws {
        let entry = sampleEntry()

        let decoded = try decodedEntry(EntryFormat.encode(entry))

        #expect(decoded.item == entry.item)
        #expect(decoded.sequence == entry.sequence)
        #expect(decoded.addedAt == entry.addedAt)
        #expect(decoded.state == entry.state)
        #expect(decoded.attempts == entry.attempts)
        #expect(decoded.heldSince == entry.heldSince)
        #expect(decoded.handedOverAt == entry.handedOverAt)
        #expect(decoded.isRedelivered == entry.isRedelivered)
        #expect(decoded.isResendRequested == entry.isResendRequested)
        #expect(decoded.isAddedBeforeLoading == entry.isAddedBeforeLoading)
    }

    @Test func whatsKeptOnlyInMemoryIsntSaved() throws {
        var entry = sampleEntry()
        entry.retryMark = .seconds(5)
        entry.isBackingOffAfterRefusal = true
        entry.missedTries = 3
        entry.sendID = 9
        entry.isResendRequestedDuringSend = true

        let decoded = try decodedEntry(EntryFormat.encode(entry))

        #expect(decoded.retryMark == nil)
        #expect(decoded.isBackingOffAfterRefusal == false)
        #expect(decoded.missedTries == 0)
        #expect(decoded.sendID == nil)
        #expect(decoded.isResendRequestedDuringSend == false)
    }

    @Test(arguments: [DeliveryState.queued, .sending])
    func anEntryNotYetAcceptedComesBack(state: DeliveryState) throws {
        var entry = Entry(item: item("1"), sequence: 0, addedAt: testStartDate)
        entry.state = state

        #expect(try decodedEntry(EntryFormat.encode(entry)).state == state)
    }

    /// The entry the golden records hold.
    private func stableEntry(replacementKey: String? = "post") -> Entry {
        var entry = Entry(
            item: Outbox.Item(
                id: "m1",
                destination: "ana",
                payload: Data([0xCA, 0xFE]),
                priority: .high,
                replacementKey: replacementKey
            ),
            sequence: 7,
            addedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        entry.state = .accepted
        entry.attempts = 3
        entry.heldSince = Date(timeIntervalSince1970: 1_800_000_060)
        entry.isRedelivered = true
        return entry
    }

    @Test func theFormatIsStable() throws {
        let entry = stableEntry()

        #expect(try Hex.encode(EntryFormat.encode(entry)) == Self.golden)
        #expect(try decodedEntry(Hex.decode(Self.golden)).item == entry.item)
    }

    @Test func anEntryWrittenBeforeItemsHadReplacementKeysComesBackWithout() throws {
        let entry = stableEntry(replacementKey: nil)

        let decoded = try decodedEntry(Hex.decode(Self.firstVersionGolden))

        #expect(decoded.item == entry.item)
        #expect(decoded.sequence == entry.sequence)
        #expect(decoded.addedAt == entry.addedAt)
        #expect(decoded.state == entry.state)
        #expect(decoded.attempts == entry.attempts)
        #expect(decoded.heldSince == entry.heldSince)
        #expect(decoded.isRedelivered == entry.isRedelivered)
    }

    @Test func anEntryWithoutAReplacementKeyComesBackWithout() throws {
        let entry = stableEntry(replacementKey: nil)

        #expect(try decodedEntry(EntryFormat.encode(entry)).item.replacementKey == nil)
    }

    @Test(arguments: [DeliveryState.failed(.expired), .delivered, .read])
    func anEntryThatLeftTheOutboxIsNeverSaved(state: DeliveryState) {
        var entry = sampleEntry()
        entry.state = state

        #expect(throws: WireError.valueOutOfRange) {
            try EntryFormat.encode(entry)
        }
    }

    @Test func aRecordANewerVersionWroteIsReportedNotRead() throws {
        guard case .newerVersion(let version) = try EntryFormat.decode(Data([0x03, 0x01, 0x02])) else {
            Issue.record("Expected a newer version")
            return
        }
        #expect(version == 3)
    }

    @Test func aRecordCutShortIsRefused() throws {
        let data = try EntryFormat.encode(sampleEntry())

        for length in 0..<data.count {
            #expect(throws: WireError.self) {
                try EntryFormat.decode(data.prefix(length))
            }
        }
    }

    @Test func aRecordWithBytesLeftOverIsRefused() throws {
        let data = try EntryFormat.encode(sampleEntry()) + [0x00]

        #expect(throws: WireError.trailingBytes(count: 1)) {
            try EntryFormat.decode(data)
        }
    }

    @Test(arguments: [
        // Offsets of the priority, the expiration date's marker, the state, and the flags, with the first flag the
        // version doesn't know: version 1 has no mark for an entry added before the load.
        (EntryFormatTests.firstVersionGolden, [(11, 3), (12, 2), (22, 3), (34, 4)]),
        // And of the replacement key's marker, in the version that has one.
        (EntryFormatTests.golden, [(11, 3), (12, 2), (13, 2), (28, 3), (40, 8)])
    ] as [(String, [(Int, UInt8)])])
    func valuesNoEncoderWritesAreRefused(record: String, changes: [(Int, UInt8)]) throws {
        let golden = try Hex.decode(record)
        for (offset, value) in changes {
            var bytes = golden
            bytes[offset] = value
            #expect(throws: WireError.valueOutOfRange) {
                try EntryFormat.decode(bytes)
            }
        }
    }

    @Test func anAcceptedRecordThatNamesNoTransportIsRefused() throws {
        var entry = Entry(item: item("1"), sequence: 0, addedAt: testStartDate)
        entry.state = .sending
        var bytes = try EntryFormat.encode(entry)
        // The state is followed by the attempts, two empty dates and the flags, a byte each here: change "sending"
        // to "accepted".
        let stateOffset = bytes.count - 5
        #expect(bytes[stateOffset] == 1)
        bytes[stateOffset] = 2

        #expect(throws: WireError.valueOutOfRange) {
            try EntryFormat.decode(bytes)
        }
    }

    @Test func aFileIsNamedAfterItsItemAlone() {
        let name = EntryFiles.name(for: Key(destination: "ana", id: "1"))

        #expect(name.count == 64)
        #expect(name == EntryFiles.name(for: Key(destination: "ana", id: "1")))
        #expect(name != EntryFiles.name(for: Key(destination: "an", id: "a1")))
        #expect(name != EntryFiles.name(for: Key(destination: "1", id: "ana")))
    }
}
