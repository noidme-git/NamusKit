import Foundation
import Testing
@testable import NamusKitSearch

/// Saving, replacing, removing and counting documents, and narrowing searches with filters.
struct SearchIndexWritingTests {
    // MARK: - Saving

    @Test func savingADocumentWithTheSameIDReplacesIt() async throws {
        let index = try await SearchIndex.holding([message("a", "the code is seven")])
        try await index.save(message("a", "the code is eight"))
        #expect(try await index.ids(for: "seven").isEmpty)
        #expect(try await index.ids(for: "eight") == ["a"])
        #expect(try await index.count() == 1)
    }

    @Test func savingTheSameDocumentAgainKeepsOneOfIt() async throws {
        let document = message("a", "the north gate", keywords: ["Alice"])
        let index = try await SearchIndex.holding([document])
        try await index.save(document)
        try await index.save([document, document])
        #expect(try await index.count() == 1)
        #expect(try await index.ids(for: "alice gate") == ["a"])
    }

    @Test func ofABatchsDocumentsWithOneIDTheLastIsKept() async throws {
        let index = SearchIndex(storage: .inMemory)
        try await index.save([message("a", "first words"), message("b", "other"), message("a", "last words")])
        #expect(try await index.count() == 2)
        #expect(try await index.ids(for: "first").isEmpty)
        #expect(try await index.ids(for: "last") == ["a"])
    }

    @Test func aDocumentMovedToAnotherContainerIsFoundThere() async throws {
        let index = try await SearchIndex.holding([message("a", "the gate", in: "alice")])
        try await index.save(message("a", "the gate", in: "bob"))
        #expect(try await index.ids(for: SearchQuery("gate", filter: .container("bob"))) == ["a"])
        #expect(try await index.ids(for: SearchQuery("gate", filter: .container("alice"))).isEmpty)
    }

    @Test func aDocumentsNewKeywordsAreSearched() async throws {
        let index = try await SearchIndex.holding([message("a", "the gate", keywords: ["Alice"])])
        try await index.save(message("a", "the gate", keywords: ["Bob"]))
        #expect(try await index.ids(for: "alice").isEmpty)
        #expect(try await index.ids(for: "bob") == ["a"])
    }

    @Test func savesFromManyTasksAreAllKept() async throws {
        let index = SearchIndex(storage: .inMemory)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 0..<50 {
                group.addTask {
                    try await index.save(message("m\(number)", "message number \(number) at the gate"))
                }
            }
            try await group.waitForAll()
        }
        #expect(try await index.count() == 50)
        #expect(try await index.ids(for: "gate").count == 50)
    }

    // MARK: - Removing

    @Test func aRemovedDocumentIsntFound() async throws {
        let index = try await SearchIndex.holding([message("a", "the gate"), message("b", "the gate")])
        try await index.remove("a")
        #expect(try await index.ids(for: "gate") == ["b"])
        try await index.remove(["b", "never saved"])
        #expect(try await index.ids(for: "gate").isEmpty)
        #expect(try await index.count() == 0)
    }

    @Test func removingAnIDTheIndexDoesntHoldDoesNothing() async throws {
        let index = try await SearchIndex.holding([message("a", "the gate")])
        try await index.remove("b")
        try await index.remove([])
        #expect(try await index.count() == 1)
    }

    @Test func removingAKindLeavesTheOtherKinds() async throws {
        let index = try await SearchIndex.holding([
            message("m1", "Alice said hello"),
            SearchDocument(id: "c1", kind: .contact, title: "Alice", date: start)
        ])
        try await index.removeAll(matching: .kind(.message))
        #expect(try await index.ids(for: "alice") == ["c1"])
        #expect(try await index.count(matching: .kind(.message)) == 0)
        #expect(try await index.count(matching: .kind(.contact)) == 1)
    }

    @Test func removingAContainerLeavesTheOtherContainers() async throws {
        let index = try await SearchIndex.holding([
            message("a1", "the gate", in: "alice"),
            message("a2", "the lake", in: "alice"),
            message("b1", "the gate", in: "bob"),
            message("n1", "the gate", in: nil)
        ])
        try await index.removeAll(matching: .container("alice"))
        #expect(Set(try await index.ids(for: "the")) == ["b1", "n1"])
    }

    @Test func removingByDateTakesOnlyOlderDocuments() async throws {
        let index = try await SearchIndex.holding([
            message("old", "the gate", in: "alice", at: minutes(0)),
            message("cutoff", "the gate", in: "alice", at: minutes(10)),
            message("other", "the gate", in: "bob", at: minutes(0))
        ])
        // A conversation's messages from before the cutoff: the cutoff itself stays.
        try await index.removeAll(matching: SearchFilter(containers: ["alice"], dates: .distantPast..<minutes(10)))
        #expect(Set(try await index.ids(for: "gate")) == ["cutoff", "other"])
        try await index.removeAll(matching: SearchFilter(dates: .distantPast..<minutes(10)))
        #expect(try await index.ids(for: "gate") == ["cutoff"])
    }

    @Test func removingEverythingEmptiesTheIndex() async throws {
        let index = try await SearchIndex.holding([message("a", "the gate"), message("b", "the lake")])
        try await index.removeAll()
        #expect(try await index.count() == 0)
        #expect(try await index.ids(for: "the").isEmpty)
        try await index.save(message("c", "the gate"))
        #expect(try await index.ids(for: "gate") == ["c"])
    }

    @Test func aFilterWithAnEmptySetCoversNothing() async throws {
        let index = try await SearchIndex.holding([message("a", "the gate")])
        try await index.removeAll(matching: SearchFilter(kinds: []))
        try await index.removeAll(matching: SearchFilter(containers: []))
        try await index.removeAll(matching: SearchFilter(dates: minutes(5)..<minutes(5)))
        #expect(try await index.count() == 1)
        #expect(try await index.count(matching: SearchFilter(kinds: [])) == 0)
        #expect(try await index.ids(for: SearchQuery("gate", filter: SearchFilter(containers: []))).isEmpty)
    }

    // MARK: - Filtering searches and counts

    @Test func aSearchCoversOnlyWhatItsFilterDoes() async throws {
        let index = try await SearchIndex.holding([
            message("alice-old", "the gate", in: "alice", at: minutes(0)),
            message("alice-new", "the gate", in: "alice", at: minutes(10)),
            message("bob", "the gate", in: "bob", at: minutes(10)),
            SearchDocument(id: "note", kind: .note, title: "gate codes", date: minutes(10))
        ])
        func found(_ filter: SearchFilter) async throws -> Set<String> {
            Set(try await index.ids(for: SearchQuery("gate", filter: filter)))
        }
        #expect(try await found(.all) == ["alice-old", "alice-new", "bob", "note"])
        #expect(try await found(.kind(.note)) == ["note"])
        #expect(try await found(SearchFilter(kinds: [.message, .note])) == ["alice-old", "alice-new", "bob", "note"])
        #expect(try await found(.container("alice")) == ["alice-old", "alice-new"])
        #expect(try await found(SearchFilter(containers: ["alice", "bob"])) == ["alice-old", "alice-new", "bob"])
        #expect(try await found(SearchFilter(dates: minutes(5)..<minutes(15))) == ["alice-new", "bob", "note"])
        #expect(try await found(SearchFilter(kinds: [.message], containers: ["alice"], dates: minutes(5)..<minutes(15)))
            == ["alice-new"])
    }

    @Test func aCountCoversWhatItsFilterDoes() async throws {
        let index = try await SearchIndex.holding([
            message("a", "one", in: "alice", at: minutes(0)),
            message("b", "two", in: "alice", at: minutes(10)),
            message("c", "three", in: "bob", at: minutes(10))
        ])
        #expect(try await index.count() == 3)
        #expect(try await index.count(matching: .container("alice")) == 2)
        #expect(try await index.count(matching: SearchFilter(dates: minutes(5)..<minutes(15))) == 2)
        #expect(try await index.count(matching: .kind(.contact)) == 0)
    }
}
