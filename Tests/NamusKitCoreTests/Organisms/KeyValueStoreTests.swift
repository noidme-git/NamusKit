import Foundation
import Testing
@testable import NamusKitCore

@Suite(.timeLimit(.minutes(1)))
struct InMemoryKeyValueStoreTests {
    @Test func savesReadsAndRemovesValues() {
        let store = InMemoryKeyValueStore()
        #expect(store.load("theme") == nil)
        store.save(Data("dark".utf8), to: "theme")
        #expect(store.load("theme") == Data("dark".utf8))
        store.save(Data("light".utf8), to: "theme")
        #expect(store.load("theme") == Data("light".utf8))
        store.remove("theme")
        #expect(store.load("theme") == nil)
    }

    @Test func startsWithTheValuesItIsGiven() {
        let store = InMemoryKeyValueStore(["theme": Data("dark".utf8)])
        #expect(store.load("theme") == Data("dark".utf8))
    }

    @Test func removingAKeyLeavesTheOthers() {
        let store = InMemoryKeyValueStore(["theme": Data("dark".utf8), "font": Data("large".utf8)])
        store.remove("theme")
        store.remove("missing")
        #expect(store.load("theme") == nil)
        #expect(store.load("font") == Data("large".utf8))
    }

    @Test func worksThroughTheKeyValueStoreProtocol() {
        let store: any KeyValueStore = InMemoryKeyValueStore()
        store.save(Data("dark".utf8), to: "theme")
        #expect(store.load("theme") == Data("dark".utf8))
        store.remove("theme")
        #expect(store.load("theme") == nil)
    }

    @Test func removeAllForgetsEveryValue() {
        let store = InMemoryKeyValueStore(["a": Data([1]), "b": Data([2])])
        store.removeAll()
        #expect(store.load("a") == nil)
        #expect(store.load("b") == nil)
    }

    @Test func valuesWrittenFromManyTasksAreAllKept() async {
        let store = InMemoryKeyValueStore()
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<200 {
                group.addTask { store.save(Data([UInt8(index % 256)]), to: "key\(index)") }
            }
        }
        #expect((0..<200).allSatisfy { store.load("key\($0)") == Data([UInt8($0 % 256)]) })
    }
}

/// These use a suite of their own, removed afterwards, so they never see or change the test runner's own defaults.
struct UserDefaultsKeyValueStoreTests {
    func withSuite(_ body: (UserDefaultsKeyValueStore, String) throws -> Void) throws {
        let suiteName = "NamusKitCoreTests.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let store = try #require(UserDefaultsKeyValueStore(suiteName: suiteName))
        try body(store, suiteName)
    }

    @Test func savesReadsAndRemovesValuesInItsSuite() throws {
        try withSuite { store, suiteName in
            #expect(store.suiteName == suiteName)
            #expect(store.load("theme") == nil)
            store.save(Data("dark".utf8), to: "theme")
            #expect(store.load("theme") == Data("dark".utf8))
            store.remove("theme")
            #expect(store.load("theme") == nil)
        }
    }

    @Test func twoStoresOnOneSuiteShareTheirValues() throws {
        try withSuite { store, suiteName in
            let other = try #require(UserDefaultsKeyValueStore(suiteName: suiteName))
            store.save(Data("dark".utf8), to: "theme")
            #expect(other.load("theme") == Data("dark".utf8))
        }
    }

    @Test func removeAllEmptiesTheSuite() throws {
        try withSuite { store, _ in
            store.save(Data([1]), to: "a")
            store.save(Data([2]), to: "b")
            store.removeAll()
            #expect(store.load("a") == nil)
            #expect(store.load("b") == nil)
        }
    }

    @Test func aValueThatIsNotDataReadsAsNil() throws {
        try withSuite { store, suiteName in
            UserDefaults(suiteName: suiteName)?.set("text", forKey: "theme")
            #expect(store.load("theme") == nil)
        }
    }

    @Test func theGlobalDomainCannotBeASuite() {
        #expect(UserDefaultsKeyValueStore(suiteName: "NSGlobalDomain") == nil)
    }

    @Test func theStandardStoreHasNoSuiteName() {
        #expect(UserDefaultsKeyValueStore().suiteName == nil)
    }
}

struct InMemorySecretStoreTests {
    @Test func savesReadsAndRemovesSecrets() {
        let store = InMemorySecretStore()
        #expect(store.load("session") == nil)
        store.save(Data("secret".utf8), to: "session")
        #expect(store.load("session") == Data("secret".utf8))
        store.remove("session")
        #expect(store.load("session") == nil)
    }

    @Test func startsWithTheSecretsItIsGiven() {
        let store = InMemorySecretStore(["session": Data("secret".utf8)])
        #expect(store.load("session") == Data("secret".utf8))
    }

    @Test func removeAllForgetsEverySecret() {
        let store = InMemorySecretStore(["a": Data([1]), "b": Data([2])])
        store.removeAll()
        #expect(store.load("a") == nil)
        #expect(store.load("b") == nil)
    }

    @Test func worksThroughTheSecretStoreProtocol() throws {
        let store: any SecretStore = InMemorySecretStore()
        try store.save(Data("secret".utf8), to: "session")
        #expect(try store.load("session") == Data("secret".utf8))
        try store.remove("session")
        #expect(try store.load("session") == nil)
    }
}
