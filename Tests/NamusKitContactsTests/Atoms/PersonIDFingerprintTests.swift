import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import Testing

@Suite("A person's identifier from their keys' fingerprint, and back")
struct PersonIDFingerprintTests {
    @Test("A fingerprint names its person by its 64 lowercase hexadecimal digits")
    func personIsTheHex() {
        let fingerprint = Identity().fingerprint

        let person = PersonID(fingerprint)

        #expect(person.rawValue == fingerprint.hexEncodedString())
        #expect(person.rawValue.count == 64)
        #expect(person.rawValue == person.rawValue.lowercased())
    }

    @Test("A fingerprint's person names that fingerprint back, and no one else's")
    func roundTrip() {
        let fingerprint = Identity().fingerprint
        let other = Identity().fingerprint

        #expect(Fingerprint(PersonID(fingerprint)) == fingerprint)
        #expect(PersonID(other) != PersonID(fingerprint))
    }

    @Test(
        "A person named any other way names no fingerprint",
        arguments: ["account-42", "abcd", String(repeating: "AB", count: 32), String(repeating: "ab", count: 33)]
    )
    func notAFingerprint(_ text: String) throws {
        let person = try #require(PersonID(rawValue: text))

        #expect(Fingerprint(person) == nil)
    }
}
