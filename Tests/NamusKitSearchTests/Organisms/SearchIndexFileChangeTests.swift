import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSearch

/// The index's file going away: deleted or replaced under an index, and erased by the app's data wipe.
struct SearchIndexFileChangeTests {
    @Test func theIndexAddsAWipeStepThatEmptiesIt() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: "search/index.sqlite", files: store))
            try await index.save(message("a", "the gate"))
            var registry = Registry()
            index.register(into: &registry)
            let steps = registry.entries(of: DataWipe.Step.self)
            #expect(steps.map(\.id) == ["search:search/index.sqlite"])

            let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()
            #expect(report.isComplete)
            #expect(try await index.count() == 0)
        }
    }

    @Test func indexesOnDifferentFilesAddDifferentWipeSteps() async throws {
        try await withStore { store in
            var registry = Registry()
            SearchIndex(storage: .file(path: "work.sqlite", files: store)).register(into: &registry)
            SearchIndex(storage: .file(path: "home.sqlite", files: store)).register(into: &registry)
            SearchIndex(storage: .inMemory).register(into: &registry)
            SearchIndex(storage: .inMemory).register(into: &registry)
            let ids = registry.entries(of: DataWipe.Step.self).map(\.id)
            #expect(ids.prefix(2) == ["search:work.sqlite", "search:home.sqlite"])
            #expect(Set(ids).count == 4)
        }
    }

    @Test func anIndexWhoseFileWasDeletedStartsANewOne() async throws {
        try await withStore { store in
            let sink = InMemoryLogSink()
            let index = SearchIndex(
                storage: .file(path: "search/index.sqlite", files: store),
                log: Log(category: "search", sink: sink, minimumLevel: .notice, now: { start })
            )
            try await index.save(message("a", "the north gate"))
            // As an app's wipe deletes the store's directory without asking the index.
            try FileManager.default.removeItem(at: store.directory)
            #expect(try await index.ids(for: "gate").isEmpty)
            #expect(try await index.count() == 0)
            try await index.save(message("b", "the south gate"))
            #expect(try await index.ids(for: "gate") == ["b"])
            #expect(sink.entries.map(\.level) == [.notice])
        }
    }

    @Test func anIndexUsesTheFileAnotherIndexPutInItsPlace() async throws {
        try await withStore { store in
            let storage = SearchIndex.Storage.file(path: "index.sqlite", files: store)
            let first = SearchIndex(storage: storage)
            try await first.save(message("a", "the north gate"))
            try FileManager.default.removeItem(at: store.directory)
            // Another process makes a new file at the path.
            try await SearchIndex(storage: storage).save(message("b", "the south gate"))
            #expect(try await first.ids(for: "gate") == ["b"])
            try await first.save(message("c", "the east gate"))
            #expect(try await SearchIndex(storage: storage).count() == 2)
        }
    }
}
