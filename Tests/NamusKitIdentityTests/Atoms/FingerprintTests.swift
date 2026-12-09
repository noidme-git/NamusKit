import Foundation
import NamusKitIdentity
import Testing

struct FingerprintTests {
    let fingerprint: Fingerprint

    init() throws {
        fingerprint = try knownIdentity().fingerprint
    }

    @Test("It's SHA-256 over the label and both public keys", .tags(.knownAnswer))
    func knownAnswer() {
        #expect(fingerprint.hexEncodedString() == Vectors.fingerprintWithAlice)
    }

    @Test("Changing either key changes it", .tags(.knownAnswer))
    func coversBothKeys() throws {
        let verifyingKey = try VerifyingKey(rawRepresentation: Data(hex: Vectors.rfc8032Test1.publicKey))
        let otherVerifyingKey = try VerifyingKey(rawRepresentation: Data(hex: Vectors.rfc8032Test2.publicKey))
        let alice = try PublicAgreementKey(rawRepresentation: Data(hex: Vectors.alicePublicKey))
        let bob = try PublicAgreementKey(rawRepresentation: Data(hex: Vectors.bobPublicKey))

        let withBob = PublicIdentity(verifyingKey: verifyingKey, agreementKey: bob).fingerprint
        #expect(withBob.hexEncodedString() == Vectors.fingerprintWithBob)
        let withOtherVerifyingKey = PublicIdentity(verifyingKey: otherVerifyingKey, agreementKey: alice).fingerprint
        #expect(withOtherVerifyingKey != fingerprint)
    }

    @Test("The full form shows all 64 digits in groups of four on one line", .tags(.knownAnswer))
    func fullForm() {
        let expected = "78F2 23FE 744C E88E 31F5 52A8 DD5A 2643 6CF9 2C0E 4837 7175 3A09 8B10 7982 EFBB"
        #expect(fingerprint.formatted(.full) == expected)
        #expect(fingerprint.formatted() == expected)
    }

    @Test("The short form shows the first 16 digits in four groups", .tags(.knownAnswer))
    func shortForm() {
        #expect(fingerprint.formatted(.short) == "78F2 23FE 744C E88E")
    }

    @Test("Its styles are Foundation format styles, so generic formatting code takes them")
    func stylesAreFoundationFormatStyles() throws {
        func format<Style: FormatStyle>(_ value: Style.FormatInput, as style: Style) -> Style.FormatOutput {
            style.format(value)
        }
        #expect(format(fingerprint, as: .short) == fingerprint.formatted(.short))
        #expect(format(fingerprint, as: .full) == fingerprint.formatted(.full))
        let encoded = try JSONEncoder().encode(Fingerprint.FormatStyle.short)
        #expect(try JSONDecoder().decode(Fingerprint.FormatStyle.self, from: encoded) == .short)
        #expect(Fingerprint.FormatStyle.short != .full)
    }

    @Test("Its hexadecimal form reads back in either case")
    func hexadecimalForm() throws {
        #expect(fingerprint.description == Vectors.fingerprintWithAlice)
        #expect(try Fingerprint(hexEncoded: Vectors.fingerprintWithAlice) == fingerprint)
        #expect(try Fingerprint(hexEncoded: Vectors.fingerprintWithAlice.uppercased()) == fingerprint)
    }

    @Test("Text that isn't 64 hexadecimal digits is refused", arguments: [
        String(Vectors.fingerprintWithAlice.dropLast()),
        Vectors.fingerprintWithAlice + "0",
        Vectors.fingerprintWithAlice + "00",
        "g" + Vectors.fingerprintWithAlice.dropFirst(),
        "78F2 23FE 744C E88E 31F5 52A8 DD5A 2643 6CF9 2C0E 4837 7175 3A09 8B10 7982 EFBB",
        ""
    ])
    func malformedTextIsRefused(text: String) {
        #expect(throws: IdentityError.invalidFingerprint) {
            try Fingerprint(hexEncoded: text)
        }
    }

    @Test("Its raw form reads back")
    func rawForm() throws {
        #expect(fingerprint.rawRepresentation.count == 32)
        #expect(try Fingerprint(rawRepresentation: fingerprint.rawRepresentation) == fingerprint)
    }

    @Test("Raw bytes of the wrong length are refused", arguments: [0, 31, 33, 64])
    func wrongLengthIsRefused(length: Int) {
        #expect(throws: IdentityError.invalidFingerprint) {
            try Fingerprint(rawRepresentation: Data(count: length))
        }
    }

    @Test("Its Codable form is its hexadecimal string")
    func codableForm() throws {
        let json = try JSONEncoder().encode([fingerprint])
        #expect(String(bytes: json, encoding: .utf8) == #"["\#(Vectors.fingerprintWithAlice)"]"#)
        #expect(try JSONDecoder().decode([Fingerprint].self, from: json) == [fingerprint])
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([Fingerprint].self, from: Data(#"["78f2"]"#.utf8))
        }
    }

    @Test("Fingerprints sort by their bytes")
    func sortsByBytes() throws {
        let low = try Fingerprint(rawRepresentation: Data(repeating: 0x00, count: 32))
        let middle = try Fingerprint(rawRepresentation: Data([0x00] + [UInt8](repeating: 0xFF, count: 31)))
        let high = try Fingerprint(rawRepresentation: Data(repeating: 0x01, count: 32))
        #expect([high, low, middle].sorted() == [low, middle, high])
    }
}
