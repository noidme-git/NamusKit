import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitTesting
import Testing

/// What an operator document source logs under "nostr.operator-documents": how many copies came and how many were
/// valid, the age of the copy it uses, the fallbacks it takes and the store's failures; never a document, a key or the
/// identifier.
extension LogCoverageTests {
    @Test func anOperatorDocumentSourceLogsWhatItReadsAndKeeps() async throws {
        let harness = DocumentHarness(log: log)
        let socket = try await harness.open()
        let older = try DocumentHarness.document(1, age: 120, content: #"{"version":1,"note":"alice's words"}"#)
        let refused = try DocumentHarness.document(2, age: 60, content: "alice's words")

        _ = try await harness.load(answering: [older], on: socket)
        _ = try await harness.load(answering: [older, refused], on: socket)

        expectEntry(.debug, "nostr.operator-documents", "Copies of the document the relays sent: 1, valid: 1")
        expectEntry(.debug, "nostr.operator-documents", "Using the relays' copy of the document, 120 seconds old")
        expectEntry(.debug, "nostr.operator-documents", "Kept a newer copy of the document")
        expectEntry(
            .warning, "nostr.operator-documents",
            "Ignored a copy of the document its decoder refused: TestCatalogue.Refusal.notACatalogue"
        )
        expectEntry(.debug, "nostr.operator-documents", "Copies of the document the relays sent: 2, valid: 1")
        #expect(entries(saying: "Kept a newer copy").count == 1)
        expectNothingPersonal(revealing: [older, refused])
        expectNoDocumentShown()
    }

    @Test func anOperatorDocumentSourceLogsItsFallbacks() async throws {
        let store = InMemoryFileStore()
        let harness = DocumentHarness(store: store, log: log)
        let socket = try await harness.open()
        let kept = try DocumentHarness.document(1, age: 60)
        _ = try await harness.load(answering: [kept], on: socket)

        // The time limit passes before the kept copy is read, so it's 65 seconds old then.
        _ = try await harness.loadUnanswered(on: socket)
        let cancelled = Task { await harness.source.load() }
        _ = try await harness.nextRequest(on: socket)
        cancelled.cancel()
        _ = await cancelled.value
        let stranger = DocumentHarness(operators: [bob.publicKey], store: store, log: log)
        _ = try await stranger.loadUnanswered(on: stranger.open())

        expectEntry(
            .notice, "nostr.operator-documents",
            "No relay answered within the time limit: going on with the copies that came"
        )
        expectEntry(
            .notice, "nostr.operator-documents",
            "Using the kept copy of the document, 65 seconds old: the relays had no newer valid one"
        )
        expectEntry(
            .debug, "nostr.operator-documents",
            "The load was cancelled before the relays answered: going on with the copies that came"
        )
        expectEntry(
            .warning, "nostr.operator-documents",
            "Ignored the kept copy of the document: it's no longer a valid copy of an operator's"
        )
        expectEntry(.notice, "nostr.operator-documents", "No valid copy of the document, from the relays or kept")
        expectNothingPersonal(revealing: [kept])
        expectNoDocumentShown()
    }

    @Test func anOperatorDocumentSourceLogsItsStoresFailures() async throws {
        let store = FaultInjectingFileStore()
        let harness = DocumentHarness(store: store, log: log)
        let socket = try await harness.open()
        store.fail([.save], with: CoreError.outOfSpace)
        _ = try await harness.load(answering: [try DocumentHarness.document(1, age: 60)], on: socket)
        store.fail([.load], with: CoreError.deviceLocked)
        _ = try await harness.load(answering: [], on: socket)

        expectEntry(
            .warning, "nostr.operator-documents", "Couldn't keep the newest copy of the document: CoreError.outOfSpace"
        )
        expectEntry(
            .warning, "nostr.operator-documents", "Couldn't read the kept copy of the document: CoreError.deviceLocked"
        )
        expectNothingPersonal()
        expectNoDocumentShown()
    }

    @Test func anOperatorDocumentSourceLogsItsWipeStep() async {
        let store = FaultInjectingFileStore()
        let harness = DocumentHarness(store: store, log: log)
        var registry = Registry()
        harness.source.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)

        _ = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()
        store.fail([.remove], with: CoreError.permissionDenied)
        _ = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        expectEntry(.info, "nostr.operator-documents", "Removed the kept copy of the document")
        expectEntry(
            .error, "nostr.operator-documents",
            "Couldn't remove the kept copy of the document: CoreError.permissionDenied"
        )
        expectNothingPersonal()
        expectNoDocumentShown()
    }

    /// Expects no entry to show a document's content or the identifier it's kept under.
    func expectNoDocumentShown(sourceLocation: SourceLocation = #_sourceLocation) {
        for entry in sink.entries where entry.category == "nostr.operator-documents" {
            for text in ["version", DocumentHarness.identifier, DocumentHarness.path] {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
