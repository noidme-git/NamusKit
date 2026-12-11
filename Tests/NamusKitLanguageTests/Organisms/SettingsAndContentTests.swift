import Foundation
import NamusKitIdentity
import NamusKitWire
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Remote settings: the signed envelope, the canonical bytes, the app, expiry and sequence they're bound to, and each
/// key held to its declaration.
@Suite struct SettingsVerifierTests {
    /// A key made for the test run; only its public half is written in the project.
    let signer = SigningKey()
    /// The moment the tests verify at.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// An expiry a day after ``now``, as RFC 3339.
    static let tomorrow = "2027-01-16T08:00:00Z"

    /// An app whose settings take remote values signed by ``signer``, validated with `limits`.
    func app(limits: Limits = .standard) throws -> ValidatedApp {
        let publicKey = signer.verifyingKey.base64URLEncodedString()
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
            .validate(limits: limits)
    }

    /// The canonical payload text binding `values` to an app, an expiry and a sequence.
    func payload(
        _ values: String,
        app: String = "test",
        expires: String = Self.tomorrow,
        sequence: Int = 1
    ) -> String {
        #"{"app":"\#(app)","expires":"\#(expires)","sequence":\#(sequence),"values":\#(values)}"#
    }

    /// The envelope of `payload`, signed by `key`.
    func envelope(payload: String, signedBy key: SigningKey? = nil) throws -> Data {
        let signature = try (key ?? signer).signature(for: Data(payload.utf8))
        let envelope = JSONValue.object([
            "payload": .string(payload), "signature": .string(signature.base64URLEncodedString())
        ])
        return try CanonicalJSONEncoder().encode(envelope)
    }

    /// The envelope of `values` for the test app, valid until tomorrow, at sequence 1.
    func envelope(_ values: String, signedBy key: SigningKey? = nil) throws -> Data {
        try envelope(payload: payload(values), signedBy: key)
    }

    func verify(_ envelope: Data, lastSequence: Int? = nil) throws -> VerifiedSettings {
        try SettingsVerifier(app: app()).verify(envelope, at: Self.now, lastSequence: lastSequence)
    }

    @Test func signedValuesInTheirBoundsApply() throws {
        let verified = try verify(envelope(#"{"limit":15,"style":"bold"}"#))
        #expect(verified.values == ["limit": .integer(15), "style": .string("bold")])
        #expect(verified.droppedCount == 0)
        #expect(verified.sequence == 1)
        #expect(verified.expiry == DateText.date(from: Self.tomorrow))
    }

    @Test func eachKeyOutsideItsDeclarationIsDroppedAlone() throws {
        let values = #"{"extra":1,"limit":50,"local":true,"note":"too long","style":"loud"}"#
        let verified = try verify(envelope(values))
        #expect(verified.values.isEmpty)
        #expect(verified.droppedCount == 5)
    }

    @Test func aSignatureByAnotherKeyRefusesEverything() throws {
        let envelope = try envelope(#"{"limit":15}"#, signedBy: SigningKey())
        #expect(throws: LanguageError.settingsRejected(.signatureInvalid)) { try verify(envelope) }
    }

    @Test func changedValuesRefuseEverything() throws {
        var text = try #require(String(bytes: try envelope(#"{"limit":15}"#), encoding: .utf8))
        // Only the payload holds a colon and a brace; the signature's base64url never does.
        text = text.replacingOccurrences(of: ":15}", with: ":16}")
        #expect(throws: LanguageError.settingsRejected(.signatureInvalid)) { try verify(Data(text.utf8)) }
    }

    @Test func aPayloadThatIsntCanonicalIsRefused() throws {
        let envelope = try envelope(payload: payload(#"{ "limit": 15 }"#))
        #expect(throws: LanguageError.settingsRejected(.notCanonical)) { try verify(envelope) }
    }

    @Test func aPayloadForAnotherAppIsRefused() throws {
        let envelope = try envelope(payload: payload(#"{"limit":15}"#, app: "other"))
        #expect(throws: LanguageError.settingsRejected(.wrongApp)) { try verify(envelope) }
    }

    @Test func anExpiredPayloadIsRefused() throws {
        let envelope = try envelope(payload: payload(#"{"limit":15}"#, expires: "2027-01-15T08:00:00Z"))
        #expect(throws: LanguageError.settingsRejected(.expired)) { try verify(envelope) }
    }

    @Test func aPayloadIsValidForAtMostTheLongestLifetime() throws {
        // Thirty days after now, then a second more.
        let longest = try envelope(payload: payload(#"{"limit":15}"#, expires: "2027-02-14T08:00:00Z"))
        #expect(try verify(longest).values == ["limit": .integer(15)])
        let later = try envelope(payload: payload(#"{"limit":15}"#, expires: "2027-02-14T08:00:01Z"))
        #expect(throws: LanguageError.settingsRejected(.expiresTooLate)) { try verify(later) }
    }

    @Test func anOlderPayloadCantRollASettingBack() throws {
        let older = try envelope(payload: payload(#"{"limit":2}"#, sequence: 6))
        #expect(throws: LanguageError.settingsRejected(.replayed)) { try verify(older, lastSequence: 7) }
        // The same payload again changes nothing, so it's accepted.
        let same = try envelope(payload: payload(#"{"limit":15}"#, sequence: 7))
        #expect(try verify(same, lastSequence: 7).values == ["limit": .integer(15)])
    }

    @Test func aClockSetBackRevivesAnExpiredPayloadUnlessTheSequenceIsKept() throws {
        // Expired a day before now; the clock set back two days calls it valid.
        let expired = try envelope(payload: payload(#"{"limit":2}"#, expires: "2027-01-14T08:00:00Z", sequence: 6))
        let setBack = Self.now.addingTimeInterval(-2 * 24 * 60 * 60)
        let verifier = try SettingsVerifier(app: app())
        #expect(try verifier.verify(expired, at: setBack, lastSequence: nil).values == ["limit": .integer(2)])
        #expect(throws: LanguageError.settingsRejected(.replayed)) {
            try verifier.verify(expired, at: setBack, lastSequence: 7)
        }
    }

    @Test(arguments: [
        #"{"payload":"{}"}"#,
        #"{"payload":"{}","signature":"AAAA","extra":1}"#,
        #"["payload"]"#,
        #"{"payload":{},"signature":"AAAA"}"#,
        #"{"values":"{}","signature":"AAAA"}"#,
        "not JSON"
    ])
    func anEnvelopeThatIsntTheEnvelopeIsRefused(envelope: String) throws {
        #expect(throws: LanguageError.settingsRejected(.malformed)) { try verify(Data(envelope.utf8)) }
    }

    @Test(arguments: [
        #"{"limit":15}"#,
        #"{"app":"test","expires":"2027-01-16T08:00:00Z","sequence":1}"#,
        #"{"app":"test","expires":"tomorrow","sequence":1,"values":{}}"#,
        #"{"app":"test","expires":"2027-01-16T08:00:00Z","sequence":-1,"values":{}}"#,
        #"{"app":"test","expires":"2027-01-16T08:00:00Z","sequence":1.5,"values":{}}"#
    ])
    func aSignedPayloadWithoutItsBindingIsRefused(payload: String) throws {
        #expect(throws: LanguageError.settingsRejected(.malformed)) { try verify(envelope(payload: payload)) }
    }

    @Test func anEnvelopeOverTheLimitIsRefusedBeforeItsRead() throws {
        let envelope = Data(repeating: UInt8(ascii: " "), count: Limits.standard.remoteSettingsBytes + 1)
        #expect(throws: LanguageError.settingsRejected(.tooLarge)) { try verify(envelope) }
    }

    @Test func anAppWithNoRemoteSettingsTakesNone() throws {
        let app = try TestProject.minimal.validate()
        #expect(throws: LanguageError.settingsRejected(.notDeclared)) {
            try SettingsVerifier(app: app).verify(Data(#"{"payload":"{}","signature":""}"#.utf8), at: Self.now, lastSequence: nil)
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
              "types": { "Item": { "id": "id", "title": "string", "price": "money", "image": "image?" } } }
            """#)
            .validate()
    }

    @Test func contentIsRebuiltFromItsType() throws {
        let json =
            #"[{"id":"a1","title":"Mug","price":{"amount":"499.00","currency":"EUR"},"image":{"url":"https://img.example.com/a.jpg"},"secret":"x"}]"#
        let value = try ContentDecoder(app: app()).decode(Data(json.utf8), as: .list(.named("Item")))
        guard case .list(let items) = value, case .record(let fields) = items.first else {
            Issue.record("Not a list of records: \(value)")
            return
        }
        #expect(fields["secret"] == nil)
        #expect(fields["title"] == .string("Mug"))
        #expect(fields["price"] == .money(amount: Decimal(string: "499.00")!, currencyCode: "EUR"))
    }

    @Test func itemsThatDontFitAreDropped() throws {
        let json =
            #"[{"id":"a1","title":"Mug","price":{"amount":"1","currency":"EUR"}},{"id":"a2"},{"id":"a3","title":"Cup","price":{"amount":"2","currency":"EUR"},"image":{"url":"https://elsewhere.example.com/b.jpg"}}]"#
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
