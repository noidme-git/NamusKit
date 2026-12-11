import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// The renderer's value rules match NamusKitLanguage's content rules case for case: each case is read both by
/// `ValueCoercion` and by the language's public `ContentDecoder`, and both must agree, so the two owners of one rule
/// can't drift apart.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ContentRuleAgreementTests {
    static let project = MiniProject.home(
        manifest: #""images": { "hosts": ["img.example"] }"#,
        body: #"{ "type": "Spacer" }"#
    )

    /// What the language makes of `json` as `type`; nil when it refuses it.
    static func decoded(_ json: String, as type: ValueType, by decoder: ContentDecoder) -> Value? {
        try? decoder.decode(Data(json.utf8), as: type)
    }

    /// `text` as a JSON string.
    static func quoted(_ text: String) throws -> String {
        try #require(String(data: try JSONEncoder().encode(text), encoding: .utf8))
    }

    func agree(_ cases: [String], as type: ValueType, sourceLocation: SourceLocation = #_sourceLocation, _ ours: (String, TypeCatalog) -> Value?) async throws {
        let app = try await TestLoader.load(Self.project.contents, adapters: try TestRegistrations.adapters())
        let decoder = ContentDecoder(app: app)
        let types = TypeCatalog(app)
        for text in cases {
            let language = Self.decoded(try Self.quoted(text), as: type, by: decoder)
            #expect(ours(text, types) == language, "\(type) \(text.debugDescription)", sourceLocation: sourceLocation)
        }
    }

    @Test func contentText() async throws {
        try await agree(["Hello", "One\nTwo", "Tab\there", "Bell\u{7}", "Del\u{7F}", "C1\u{85}", "Hel\u{202E}lo", "Iso\u{2066}late", "Mark\u{200F}ok", ""], as: .string) { text, types in
            ValueCoercion.coerce(.string(text), to: .string, in: types)
        }
    }

    @Test func identifiers() async throws {
        try await agree(["p-1", "a b", "\u{200E}x", "", "x\ny", String(repeating: "a", count: 128), String(repeating: "a", count: 129), "caf\u{E9}"], as: .id) { text, types in
            ValueCoercion.coerce(.string(text), to: .id, in: types)
        }
    }

    @Test func dates() async throws {
        try await agree(["2026-01-01T00:00:00Z", "2026-01-01T05:30:00+05:30", "2026-01-01T00:00:00.250Z", "2026-01-01", "2026-01-01T00:00:00", "2026-01-01T00:00:00.123456789012345678901Z", "yesterday"], as: .date) { text, _ in
            ValueCoercion.date(text).map(Value.date)
        }
    }

    @Test func durations() async throws {
        try await agree(["PT5M", "PT1H30M", "P2D", "P1DT1H", "PT30M1H", "PT1H1H", "PT1234567S", "PT123456S", "PT", "P", "P12345D", "P1234D", "PT1.5S"], as: .duration) { text, _ in
            ValueCoercion.duration(text).map(Value.duration)
        }
    }

    @Test func decimals() async throws {
        try await agree(["499.00", "0.5", "00.5", "-1", "1.123456789", "1e3", "1234567890123456789", ".5", "5."], as: .decimal) { text, _ in
            ValueCoercion.decimal(text).map(Value.decimal)
        }
    }

    @Test func currencyCodes() async throws {
        let app = try await TestLoader.load(Self.project.contents, adapters: try TestRegistrations.adapters())
        let decoder = ContentDecoder(app: app)
        for code in ["INR", "inr", "US", "EURO", "\u{C9}UR"] {
            let language = Self.decoded(#"{ "amount": "1", "currency": \#(try Self.quoted(code)) }"#, as: .money, by: decoder)
            #expect(ValueCoercion.coerce(.money(amount: 1, currencyCode: code), to: .money, in: TypeCatalog(app)) == language, "\(code)")
        }
    }

    @Test func imageAddresses() async throws {
        let app = try await TestLoader.load(Self.project.contents, adapters: try TestRegistrations.adapters())
        let decoder = ContentDecoder(app: app)
        let addresses = ["https://img.example/a.jpg", "https://other.example/a.jpg", "http://img.example/a.jpg", "https://user@img.example/a.jpg", "https://img.example:8443/a.jpg", "https://img.example/a b.jpg", "https://img.example/a\\b.jpg"]
        for address in addresses {
            let language = Self.decoded(#"{ "url": \#(try Self.quoted(address)) }"#, as: .image, by: decoder)
            #expect(ValueCoercion.coerce(.record(["url": .string(address)]), to: .image, in: TypeCatalog(app)) == language, "\(address)")
        }
    }
}
