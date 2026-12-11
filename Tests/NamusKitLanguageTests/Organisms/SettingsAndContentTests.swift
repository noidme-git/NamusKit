import CryptoKit
import Foundation
import NamusKitWire
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Remote settings: the signed envelope, the canonical bytes, and each key held to its declaration.
@Suite struct SettingsVerifierTests {
    /// A key made for the test run; only its public half is written in the project.
    let signer = Curve25519.Signing.PrivateKey()

    /// An app whose settings take remote values signed by ``signer``.
    func app() throws -> ValidatedApp {
        let publicKey = Base64URL.encode(signer.publicKey.rawRepresentation)
        return try TestProject.minimal
            .manifest(
                adding: #"""
                    "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } },
                    "settings": "settings"
                    """#
            )
            .with(
                "data/config.namus.json",
                #"""
                { "namus": "0.1", "kind": "data", "id": "config",
                  "endpoints": { "settings": { "backend": "api", "method": "GET", "path": ["settings"], "response": "string" } } }
                """#
            )
            .with(
                "settings.namus.json",
                #"""
                { "namus": "0.1", "kind": "settings", "id": "settings",
                  "values": {
                    "limit": { "type": "integer", "default": 10, "range": [1, 20], "remote": true },
                    "style": { "type": "string", "default": "plain", "choices": ["plain", "bold"], "remote": true },
                    "note": { "type": "string", "default": "", "maxLength": 5, "remote": true },
                    "local": { "type": "bool", "default": false }
                  },
                  "remote": { "endpoint": "config.settings", "signedBy": "\#(publicKey)", "refresh": "PT1H" } }
                """#
            )
            .validate()
    }

    /// The envelope of `values`, signed by `key`.
    func envelope(_ values: String, signedBy key: Curve25519.Signing.PrivateKey? = nil) throws -> Data {
        let signature = try (key ?? signer).signature(for: Data(values.utf8))
        let envelope = JSONValue.object(["values": .string(values), "signature": .string(Base64URL.encode(signature))])
        return try CanonicalJSONEncoder().encode(envelope)
    }

    @Test func signedValuesInTheirBoundsApply() throws {
        let verified = try SettingsVerifier(app: app()).verify(envelope(#"{"limit":15,"style":"bold"}"#))
        #expect(verified.values == ["limit": .integer(15), "style": .string("bold")])
        #expect(verified.droppedCount == 0)
    }

    @Test func eachKeyOutsideItsDeclarationIsDroppedAlone() throws {
        let values = #"{"extra":1,"limit":50,"local":true,"note":"too long","style":"loud"}"#
        let verified = try SettingsVerifier(app: app()).verify(envelope(values))
        #expect(verified.values.isEmpty)
        #expect(verified.droppedCount == 5)
    }

    @Test func aSignatureByAnotherKeyRefusesEverything() throws {
        let payload = try envelope(#"{"limit":15}"#, signedBy: Curve25519.Signing.PrivateKey())
        #expect(throws: LanguageError.settingsRejected(.signatureInvalid)) {
            try SettingsVerifier(app: app()).verify(payload)
        }
    }

    @Test func changedValuesRefuseEverything() throws {
        var text = try #require(String(bytes: try envelope(#"{"limit":15}"#), encoding: .utf8))
        // Only the values hold a colon and a brace; the signature's base64url never does.
        text = text.replacingOccurrences(of: ":15}", with: ":16}")
        #expect(throws: LanguageError.settingsRejected(.signatureInvalid)) {
            try SettingsVerifier(app: app()).verify(Data(text.utf8))
        }
    }

    @Test func valuesThatArentCanonicalAreRefused() throws {
        let payload = try envelope(#"{ "limit": 15 }"#)
        #expect(throws: LanguageError.settingsRejected(.notCanonical)) {
            try SettingsVerifier(app: app()).verify(payload)
        }
    }

    @Test(arguments: [
        #"{"values":"{}"}"#,
        #"{"values":"{}","signature":"AAAA","extra":1}"#,
        #"["values"]"#,
        #"{"values":{},"signature":"AAAA"}"#,
        "not JSON"
    ])
    func aPayloadThatIsntTheEnvelopeIsRefused(payload: String) throws {
        #expect(throws: LanguageError.settingsRejected(.malformed)) {
            try SettingsVerifier(app: app()).verify(Data(payload.utf8))
        }
    }

    @Test func aPayloadOverTheLimitIsRefusedBeforeItsRead() throws {
        let payload = Data(repeating: UInt8(ascii: " "), count: Limits.standard.remoteSettingsBytes + 1)
        #expect(throws: LanguageError.settingsRejected(.tooLarge)) { try SettingsVerifier(app: app()).verify(payload) }
    }

    @Test func anAppWithNoRemoteSettingsTakesNone() throws {
        let app = try TestProject.minimal.validate()
        #expect(throws: LanguageError.settingsRejected(.notDeclared)) {
            try SettingsVerifier(app: app).verify(Data(#"{"values":"{}","signature":""}"#.utf8))
        }
    }
}

/// Content from outside the app, read as its declared type.
@Suite struct ContentDecoderTests {
    func app() throws -> ValidatedApp {
        try TestProject.minimal
            .manifest(adding: #""images": { "hosts": ["img.example.com"] }"#)
            .with("data/shop.namus.json", #"""
            { "namus": "0.1", "kind": "data", "id": "shop",
              "types": { "Item": { "id": "id", "title": "string", "price": "price", "image": "image?" } } }
            """#)
            .validate()
    }

    @Test func contentIsRebuiltFromItsType() throws {
        let json =
            #"[{"id":"a1","title":"Mug","price":{"amount":"499.00","currency":"INR"},"image":{"url":"https://img.example.com/a.jpg"},"secret":"x"}]"#
        let value = try ContentDecoder(app: app()).decode(Data(json.utf8), as: .list(.named("Item")))
        guard case .list(let items) = value, case .record(let fields) = items.first else {
            Issue.record("Not a list of records: \(value)")
            return
        }
        #expect(fields["secret"] == nil)
        #expect(fields["title"] == .string("Mug"))
        #expect(fields["price"] == .price(amount: Decimal(string: "499.00")!, currencyCode: "INR"))
    }

    @Test func itemsThatDontFitAreDropped() throws {
        let json =
            #"[{"id":"a1","title":"Mug","price":{"amount":"1","currency":"INR"}},{"id":"a2"},{"id":"a3","title":"Cup","price":{"amount":"2","currency":"INR"},"image":{"url":"https://elsewhere.example.com/b.jpg"}}]"#
        let value = try ContentDecoder(app: app()).decode(Data(json.utf8), as: .list(.named("Item")))
        guard case .list(let items) = value else {
            Issue.record("Not a list")
            return
        }
        #expect(items.count == 1)
    }

    @Test(arguments: [
        #"{"id":"a1","id":"a2"}"#,
        #"{"id":1e999}"#,
        "[",
        #"{"title":"Mug"}"#,
        #""just text""#
    ])
    func contentThatDoesntFitAtTheTopIsRefused(json: String) throws {
        #expect(throws: LanguageError.contentMismatch) {
            try ContentDecoder(app: app()).decode(Data(json.utf8), as: .named("Item"))
        }
    }

    @Test func contentOverItsLimitIsRefusedBeforeItsParsed() throws {
        let data = Data(repeating: UInt8(ascii: " "), count: 2_048)
        #expect(throws: LanguageError.contentMismatch) {
            try ContentDecoder(app: app()).decode(data, as: .string, maximumBytes: 1_024)
        }
    }

    @Test func contentNeverBecomesText() throws {
        #expect(throws: LanguageError.contentMismatch) {
            try ContentDecoder(app: app()).decode(Data(#""hello""#.utf8), as: .text)
        }
    }
}
// swiftlint:enable line_length
