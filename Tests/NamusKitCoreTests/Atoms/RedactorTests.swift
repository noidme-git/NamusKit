import Foundation
import Testing
@testable import NamusKitCore

@Suite(.timeLimit(.minutes(1)))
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

    #if os(macOS)
    // Exit tests run only where a test can start another process.
    @Test func aSaltShorterThanSixteenBytesIsRefused() async {
        await #expect(processExitsWith: .failure) {
            _ = Redactor(salt: Data(repeating: 1, count: 15))
        }
    }
    #endif
}
