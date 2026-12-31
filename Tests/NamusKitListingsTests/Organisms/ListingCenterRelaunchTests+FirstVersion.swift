import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitSync
import Testing

/// A store version 1 of the kit kept opens: the changes it queued go on, a report of a listing it queued is dropped
/// unsent, since reports go through a report desk now, and what the centre writes from then on is in version 2.
extension ListingCenterRelaunchTests {
    @Test("A store of version 1 opens: its changes go on, a queued report is dropped unsent, and files are version 2")
    func firstVersionStoreOpens() async throws {
        let sink = InMemoryLogSink()
        let fixture = CenterFixture(
            listings: [Samples.bicycle()],
            log: Log(category: "app", sink: sink, minimumLevel: .debug)
        )
        let delete = ListingWrite(
            id: .sample("write-delete"), request: .delete(.sample("bike-1")), creationDate: Samples.day(-1)
        )
        let report = ListingWrite.ID.sample("write-report")
        let encoder = JSONEncoder()
        try await FirstVersion.queue(
            [
                .init(
                    id: delete.id,
                    destination: "listing:bike-1",
                    write: try encoder.encode(delete),
                    request: try encoder.encode(delete.request)
                ),
                .init(
                    id: report,
                    destination: "report:bike-1",
                    write: FirstVersion.reportWrite(report),
                    request: Data(FirstVersion.reportRequest.utf8)
                )
            ],
            in: fixture
        )

        try await fixture.center.start()

        #expect(await fixture.center.outcome(of: delete.id) == .applied)
        // Taken out of the outbox unsent; or, were it read as a change, sent, or among the centre's changes at once.
        #expect(await eventually {
            let sent = await fixture.service.requests.contains { $0.key == report }
            let kept = await fixture.center.snapshot.writes.contains { $0.id == report }
            let takenOut = sink.entries.contains { $0.message.hasPrefix("Took a report queued by version 1 out") }
            return sent || kept || takenOut
        })
        #expect(await fixture.service.requests.compactMap(\.key) == [delete.id])
        #expect(await fixture.center.snapshot.writes.isEmpty)
        #expect(try fixture.store.contentsOfDirectory(at: "listings/writes").isEmpty)
        let draft = try await fixture.draft()
        #expect(try fixture.store.load("listings/drafts/\(FirstVersion.name(of: draft.id))")?.first == 2)
    }
}

/// What version 1 of the kit kept: its files, a version byte of 1 before the JSON, and its outbox's items.
enum FirstVersion {
    /// A change version 1 queued: its file, and its request in the outbox for its destination.
    struct QueuedChange {
        var id: ListingWrite.ID
        var destination: String
        /// The JSON of the change, as its file held it.
        var write: Data
        /// The JSON of its request, as the outbox's item held it.
        var request: Data
    }

    /// The JSON of a request to report the listing "bike-1", which version 1 queued as a change.
    static let reportRequest = #"{"report":{"_0":{"listingID":"bike-1","reasonID":"scam","details":"A deposit"}}}"#

    /// The JSON of the change `id` reporting the listing "bike-1", waiting to be sent, as its file held it.
    static func reportWrite(_ id: ListingWrite.ID) -> Data {
        let date = Samples.day(-1).timeIntervalSinceReferenceDate
        let fields = [
            #""id":"\#(id.rawValue)""#, #""request":\#(reportRequest)"#, #""state":{"waiting":{}}"#,
            #""creationDate":\#(date)"#
        ]
        return Data("{\(fields.joined(separator: ","))}".utf8)
    }

    /// `json` as a file of version 1 holds it.
    static func file(_ json: Data) -> Data {
        Data([1]) + json
    }

    /// The name of a record's file: its identifier's UTF-8 bytes in lowercase hex.
    static func name(of id: some RawRepresentable<String>) -> String {
        Data(id.rawValue.utf8).map { String(format: "%02x", $0) }.joined()
    }

    /// Keeps each change's file, and queues its request in the centre's outbox for its destination, as version 1 did
    /// before the app closed.
    static func queue(_ changes: [QueuedChange], in fixture: CenterFixture) async throws {
        let outbox = Outbox(
            transports: [],
            store: fixture.store,
            directory: "listings/outbox",
            clock: fixture.clock,
            now: { Samples.now }
        )
        try await outbox.start()
        for change in changes {
            try fixture.store.save(file(change.write), to: "listings/writes/\(name(of: change.id))")
            let payload = file(change.request)
            await outbox.add(Outbox.Item(id: change.id.rawValue, destination: change.destination, payload: payload))
        }
        await outbox.stop()
    }
}
