import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

/// The relay vectors' `relay-information` area: what the kit reads from a relay's information document (NIP-11), so a
/// relay publishes its `limitation` in the fields, and with the values, the kit keeps to.
///
/// Each case's `input` holds a `document`, and its `expect` the kit's reading of it: the `limitation`, written back
/// with the kit's own encoding, every fallback filled in, and the `supported_nips` it takes, in order. A document
/// that publishes every limit reads back as its own `limitation`, so a relay that renders the same values must write
/// the same object.
struct RelayInformationVectorTests {
    /// One document and the reading the kit's rules give it, as a relay's tests read the pair.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let document: JSONValue

        var testDescription: String { name }
    }

    /// A `limitation` with every field the kit reads, each above its fallback, so none can pass for one.
    static let everyLimit: JSONValue = [
        "max_message_length": 131_072,
        "max_subscriptions": 40,
        "max_limit": 1000,
        "default_limit": 200,
        "max_filters": 30,
        "max_filter_values": 64,
        "max_event_tags": 100,
        "max_content_length": 32768,
        "min_pow_difficulty": 8,
        "auth_required": true,
        "restricted_writes": true,
        "created_at_lower_limit": 604_800,
        "created_at_upper_limit": 600,
        "write_buckets": [
            "network": ["burst": 60, "refill_per_second": 3],
            "key": ["burst": 20, "refill_per_second": 0.2]
        ]
    ]

    static let samples = [
        Sample(name: "every-limit-published", document: [
            "name": "Harbour relay",
            "supported_nips": [1, 9, 11, 40, 50],
            "software": "https://example.com/relay-software",
            "version": "1.2.3",
            "limitation": everyLimit
        ]),
        Sample(name: "nothing-published", document: [:]),
        Sample(name: "four-fields-only", document: [
            "supported_nips": [1, 2, 4, 9, 11, 22, 28, 40, 70, 77],
            "limitation": ["max_message_length": 131_072, "max_subscriptions": 20, "max_limit": 500]
        ]),
        Sample(name: "one-write-bucket", document: [
            "limitation": ["write_buckets": ["key": ["burst": 20, "refill_per_second": 0.2]]]
        ]),
        Sample(name: "values-that-cant-be-limits", document: [
            "supported_nips": [11, "50", 1.5, -1],
            "limitation": [
                "max_message_length": 0,
                "max_subscriptions": -5,
                "max_limit": "lots",
                "default_limit": 0,
                "max_filters": 2.5,
                "max_filter_values": nil,
                "min_pow_difficulty": 0,
                "auth_required": "yes",
                "created_at_lower_limit": 0,
                "created_at_upper_limit": "soon",
                "write_buckets": ["network": ["burst": 0, "refill_per_second": 3], "key": ["burst": 20]]
            ]
        ]),
        Sample(name: "a-limitation-that-isnt-an-object", document: ["limitation": [1, 2, 3]])
    ]

    /// The kit's reading of `document`, as the fetcher reads an answer's body.
    static func reading(_ document: JSONValue) throws -> RelayInformationReading {
        let information = try #require(RelayInformation(document: try JSONEncoder().encode(document)))
        let numbers = information.supportedNIPs.sorted()
        return RelayInformationReading(limitation: information.limits, supportedNIPs: numbers)
    }

    @Test func aDocumentPublishingEveryLimitReadsBackAsItsOwnLimitation() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let readBack = try encoder.encode(try Self.reading(["limitation": Self.everyLimit]).limitation)
        #expect(try JSONValue(parsing: readBack) == Self.everyLimit)
    }

    @Test func theRelayInformationAreaIsWhatTheKitMakes() throws {
        let cases = try Self.samples.map { sample in
            RelayVectors.Case(
                sample.name, input: ["document": sample.document], expect: try Self.reading(sample.document)
            )
        }
        try RelayVectors.check(area: "relay-information", cases)
    }
}

/// What the kit makes of an information document, as the area's `expect` holds it.
struct RelayInformationReading: Encodable, Sendable {
    let limitation: RelayLimits
    let supportedNIPs: [Int]

    enum CodingKeys: String, CodingKey {
        case limitation
        case supportedNIPs = "supported_nips"
    }
}
