import Foundation
import Testing
@testable import NamusKitCore

struct InMemoryKeyValueStoreTests {
    @Test func savesReadsAndRemovesValues() {
        let store = InMemoryKeyValueStore()
        #expect(store.data(for: "theme") == nil)
        store.set(Data("dark".utf8), for: "theme")
        #expect(store.data(for: "theme") == Data("dark".utf8))
        store.set(Data("light".utf8), for: "theme")
        #expect(store.data(for: "theme") == Data("light".utf8))
        store.set(nil, for: "theme")
        #expect(store.data(for: "theme") == nil)
    }

    @Test func startsWithTheValuesItIsGiven() {
        let store = InMemoryKeyValueStore(["theme": Data("dark".utf8)])
        #expect(store.data(for: "theme") == Data("dark".utf8))
    }

    @Test func removeAllForgetsEveryValue() {
        let store = InMemoryKeyValueStore(["a": Data([1]), "b": Data([2])])
        store.removeAll()
        #expect(store.data(for: "a") == nil)
        #expect(store.data(for: "b") == nil)
    }

    @Test func valuesWrittenFromManyTasksAreAllKept() async {
        let store = InMemoryKeyValueStore()
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<200 {
                group.addTask { store.set(Data([UInt8(index % 256)]), for: "key\(index)") }
            }
        }
        #expect((0..<200).allSatisfy { store.data(for: "key\($0)") == Data([UInt8($0 % 256)]) })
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
            #expect(store.data(for: "theme") == nil)
            store.set(Data("dark".utf8), for: "theme")
            #expect(store.data(for: "theme") == Data("dark".utf8))
            store.set(nil, for: "theme")
            #expect(store.data(for: "theme") == nil)
        }
    }

    @Test func twoStoresOnOneSuiteShareTheirValues() throws {
        try withSuite { store, suiteName in
            let other = try #require(UserDefaultsKeyValueStore(suiteName: suiteName))
            store.set(Data("dark".utf8), for: "theme")
            #expect(other.data(for: "theme") == Data("dark".utf8))
        }
    }

    @Test func removeAllEmptiesTheSuite() throws {
        try withSuite { store, _ in
            store.set(Data([1]), for: "a")
            store.set(Data([2]), for: "b")
            store.removeAll()
            #expect(store.data(for: "a") == nil)
            #expect(store.data(for: "b") == nil)
        }
    }

    @Test func aValueThatIsNotDataReadsAsNil() throws {
        try withSuite { store, suiteName in
            UserDefaults(suiteName: suiteName)?.set("text", forKey: "theme")
            #expect(store.data(for: "theme") == nil)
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
        #expect(store.data(for: "session") == nil)
        store.set(Data("secret".utf8), for: "session")
        #expect(store.data(for: "session") == Data("secret".utf8))
        store.set(nil, for: "session")
        #expect(store.data(for: "session") == nil)
    }

    @Test func startsWithTheSecretsItIsGiven() {
        let store = InMemorySecretStore(["session": Data("secret".utf8)])
        #expect(store.data(for: "session") == Data("secret".utf8))
    }

    @Test func removeAllForgetsEverySecret() {
        let store = InMemorySecretStore(["a": Data([1]), "b": Data([2])])
        store.removeAll()
        #expect(store.data(for: "a") == nil)
        #expect(store.data(for: "b") == nil)
    }

    @Test func worksThroughTheSecretStoreProtocol() throws {
        let store: any SecretStore = InMemorySecretStore()
        try store.set(Data("secret".utf8), for: "session")
        #expect(try store.data(for: "session") == Data("secret".utf8))
    }
}
