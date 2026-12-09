import Foundation
import Testing
@testable import NamusKitCore

/// A redactor that keeps its salt in a secret store: made once, used again, and replaced or left unkept when the store
/// can't serve it.
struct RedactorKeptSaltTests {
    @Test func theFirstRedactorMakesAndKeepsASalt() throws {
        let store = InMemorySecretStore()
        let first = Redactor(keepingSaltIn: store, key: "log.salt")
        let salt = try #require(store.load("log.salt"))
        #expect(salt.count == 32)
        let second = Redactor(keepingSaltIn: store, key: "log.salt")
        #expect(second.redact("peer-42") == first.redact("peer-42"))
        #expect(store.load("log.salt") == salt)
    }

    @Test func aKeptSaltIsUsed() {
        let store = InMemorySecretStore(["log.salt": testSalt])
        #expect(Redactor(keepingSaltIn: store, key: "log.salt").redact("peer-42") == "<id:48ee1f>")
    }

    @Test func aKeptSaltThatIsTooShortIsReplaced() throws {
        let store = InMemorySecretStore(["log.salt": Data(repeating: 1, count: 8)])
        _ = Redactor(keepingSaltIn: store, key: "log.salt")
        let salt = try #require(store.load("log.salt"))
        #expect(salt.count == 32)
    }

    @Test func removingTheSaltMakesANewOne() throws {
        let store = InMemorySecretStore()
        _ = Redactor(keepingSaltIn: store, key: "log.salt")
        let first = try #require(store.load("log.salt"))
        store.remove("log.salt")
        _ = Redactor(keepingSaltIn: store, key: "log.salt")
        let second = try #require(store.load("log.salt"))
        #expect(second != first)
    }

    @Test func aStoreThatCannotBeReadKeepsItsSaltAndTheRedactorStillHashes() {
        let store = LockedSecretStore()
        let first = Redactor(keepingSaltIn: store, key: "log.salt")
        let second = Redactor(keepingSaltIn: store, key: "log.salt")
        #expect(first.redact("peer-42").wholeMatch(of: /<id:[0-9a-f]{6}>/) != nil)
        // Each hashes with a salt of its own, which isn't kept.
        #expect(first.redact("peer-42") != second.redact("peer-42"))
        #expect(store.saves.value == 0)
    }

    @Test func aSaltTheStoreCannotSaveStillServesTheRedactor() {
        let redactor = Redactor(keepingSaltIn: FullSecretStore(), key: "log.salt")
        #expect(redactor.redact("peer-42") == redactor.redact("peer-42"))
    }
}
