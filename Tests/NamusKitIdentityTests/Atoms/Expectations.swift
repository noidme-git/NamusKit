import Foundation
import NamusKitIdentity
import Testing

/// Expects that no text form of `value` (its description, its debug description or its dump) shows `secret` in
/// hexadecimal, base64, base64url or as a list of byte values.
func expectRedacted(_ value: Any, hiding secret: Data, sourceLocation: SourceLocation = #_sourceLocation) {
    var dumped = ""
    dump(value, to: &dumped)
    let textForms = [String(describing: value), String(reflecting: value), dumped]

    let hex = secret.map { String(format: "%02x", $0) }.joined()
    let base64 = secret.base64EncodedString()
    let base64URL = base64.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
    let byteList = secret.prefix(8).map(String.init).joined(separator: ", ")
    let secretForms = [hex, hex.uppercased(), String(base64.prefix(40)), String(base64URL.prefix(40)), byteList]

    for (index, textForm) in textForms.enumerated() {
        for secretForm in secretForms {
            #expect(textForm.contains(secretForm) == false, "Text form \(index) shows the secret",
                    sourceLocation: sourceLocation)
        }
    }
}

/// Expects two identities to hold the same private keys and so the same public identity.
func expectSameKeys(_ identity: Identity, _ expected: Identity, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(identity.signingKey.rawRepresentation == expected.signingKey.rawRepresentation,
            sourceLocation: sourceLocation)
    #expect(identity.agreementKey.rawRepresentation == expected.agreementKey.rawRepresentation,
            sourceLocation: sourceLocation)
    #expect(identity.publicIdentity == expected.publicIdentity, sourceLocation: sourceLocation)
}

/// The identity RFC 8032 test 1's seed and RFC 7748's Alice make.
func knownIdentity() throws -> Identity {
    try Identity(
        signingKey: SigningKey(rawRepresentation: Data(hex: Vectors.rfc8032Test1.seed)),
        agreementKey: PrivateAgreementKey(rawRepresentation: Data(hex: Vectors.alicePrivateKey))
    )
}

/// The identity RFC 8032 test 2's seed and `agreementKey` make: RFC 7748's Bob by default.
func secondKnownIdentity(agreementKey: String = Vectors.bobPrivateKey) throws -> Identity {
    try Identity(
        signingKey: SigningKey(rawRepresentation: Data(hex: Vectors.rfc8032Test2.seed)),
        agreementKey: PrivateAgreementKey(rawRepresentation: Data(hex: agreementKey))
    )
}
