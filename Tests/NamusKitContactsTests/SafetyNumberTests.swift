import Foundation
import NamusKitContacts
import NamusKitIdentity
import Testing

struct SafetyNumberTests {
    /// The number for the two published test identities, computed apart from this kit from the steps in its data
    /// formats article.
    static let knownNumber = "232813661580360676987283536934074687402305471928705843243866"

    @Test("Two known identities give the published number")
    func knownVector() throws {
        let first = try KnownIdentities.first()
        let second = try KnownIdentities.second()
        // The vector's identities, as the Identity kit fingerprints them.
        #expect(first.fingerprint.hexEncodedString().hasPrefix("78f223fe744ce88e"))
        #expect(second.fingerprint.hexEncodedString().hasPrefix("df2eda8fd567148f"))
        #expect(SafetyNumber(between: first, and: second).digits == Self.knownNumber)
    }

    @Test("The order of the two identities doesn't matter")
    func orderDoesNotMatter() {
        let mine = Identity().publicIdentity
        let them = Identity().publicIdentity
        #expect(SafetyNumber(between: mine, and: them) == SafetyNumber(between: them, and: mine))
    }

    @Test("A number is 60 digits in twelve groups of five")
    func shape() throws {
        let number = SafetyNumber(between: try KnownIdentities.first(), and: try KnownIdentities.second())
        let isDecimal = number.digits.allSatisfy { $0.isASCII && $0.isNumber }
        #expect(number.digits.count == 60)
        #expect(isDecimal)
        #expect(number.groups.count == 12)
        #expect(number.groups.allSatisfy { $0.count == 5 })
        #expect(number.groups.joined() == number.digits)
        #expect(number.formatted() == number.groups.joined(separator: " "))
        #expect(number.formatted().hasPrefix("23281 36615 80360"))
        #expect(number.description == number.digits)
    }

    @Test("New keys on either side give another number")
    func newKeysChangeTheNumber() {
        let mine = Identity().publicIdentity
        let them = Identity().publicIdentity
        let number = SafetyNumber(between: mine, and: them)
        #expect(SafetyNumber(between: mine, and: Identity().publicIdentity) != number)
        #expect(SafetyNumber(between: Identity().publicIdentity, and: them) != number)
    }

    @Test("An identity with itself gives its own half twice")
    func sameIdentityTwice() throws {
        let first = try KnownIdentities.first()
        let number = SafetyNumber(between: first, and: first)
        #expect(number.digits == String(Self.knownNumber.prefix(30)) + String(Self.knownNumber.prefix(30)))
    }
}
