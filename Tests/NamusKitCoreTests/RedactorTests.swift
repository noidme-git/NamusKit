import Foundation
import Testing
@testable import NamusKitCore

struct RedactorTests {
    let redactor = Redactor(salt: testSalt)

    /// Tokens computed independently with Python: `hmac.new(bytes(range(32)), identifier, "sha256").hexdigest()[:6]`.
    @Test(arguments: [
        ("peer-42", "<id:48ee1f>"),
        ("", "<id:d38b42>"),
        ("Zo\u{EB}", "<id:895eaa>")
    ])
    func aTokenIsTheStartOfTheSaltedHMAC(identifier: String, token: String) {
        #expect(redactor.redact(identifier) == token)
    }

    @Test func dataIsHashedAsItsBytes() {
        #expect(redactor.redact(Data([0, 1, 2, 255])) == "<id:0c4a42>")
    }

    @Test func aStringAndItsUTF8BytesGetTheSameToken() {
        #expect(redactor.redact("peer-42") == redactor.redact(Data("peer-42".utf8)))
    }

    @Test func canonicallyEquivalentStringsGetTheSameToken() {
        #expect(redactor.redact("Zo\u{EB}") == redactor.redact("Zoe\u{308}"))
    }

    @Test func caseMatters() {
        #expect(redactor.redact("ABC") != redactor.redact("abc"))
    }

    @Test func anIdentifierGetsTheSameTokenEveryTime() {
        #expect(redactor.redact("peer-42") == redactor.redact("peer-42"))
        #expect(Redactor(salt: testSalt).redact("peer-42") == redactor.redact("peer-42"))
    }

    @Test func anotherSaltGivesAnotherToken() {
        #expect(Redactor(salt: Data(repeating: 7, count: 32)).redact("peer-42") == "<id:907eaf>")
    }

    @Test func aTokenIsSixLowercaseHexDigits() {
        let token = Redactor().redact("anything")
        #expect(token.wholeMatch(of: /<id:[0-9a-f]{6}>/) != nil)
    }

    @Test func descriptionsAreHashed() {
        #expect(redactor.redact(42) == redactor.redact("42"))
    }

    // MARK: Keeping the salt

    @Test func theFirstRedactorMakesAndKeepsASalt() throws {
        let store = InMemoryKeyValueStore()
        let first = Redactor(keepingSaltIn: store, key: "log.salt")
        let salt = try #require(store.data(for: "log.salt"))
        #expect(salt.count == 32)
        let second = Redactor(keepingSaltIn: store, key: "log.salt")
        #expect(second.redact("peer-42") == first.redact("peer-42"))
        #expect(store.data(for: "log.salt") == salt)
    }

    @Test func aKeptSaltIsUsed() {
        let store = InMemoryKeyValueStore(["log.salt": testSalt])
        #expect(Redactor(keepingSaltIn: store, key: "log.salt").redact("peer-42") == "<id:48ee1f>")
    }

    @Test func aKeptSaltThatIsTooShortIsReplaced() throws {
        let store = InMemoryKeyValueStore(["log.salt": Data(repeating: 1, count: 8)])
        _ = Redactor(keepingSaltIn: store, key: "log.salt")
        let salt = try #require(store.data(for: "log.salt"))
        #expect(salt.count == 32)
    }

    @Test func removingTheSaltMakesANewOne() throws {
        let store = InMemoryKeyValueStore()
        _ = Redactor(keepingSaltIn: store, key: "log.salt")
        let first = try #require(store.data(for: "log.salt"))
        store.set(nil, for: "log.salt")
        _ = Redactor(keepingSaltIn: store, key: "log.salt")
        let second = try #require(store.data(for: "log.salt"))
        #expect(second != first)
    }
}
