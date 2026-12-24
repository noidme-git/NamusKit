import NamusKitNostr
import Testing

/// The kit's one table of kinds: each named kind's number, as its NIP gives it, and how relays keep its events, as
/// NIP-01's ranges say.
struct KindTableTests {
    /// How relays keep a kind's events (NIP-01).
    enum Keeping: Sendable, CustomTestStringConvertible {
        /// Every event is kept.
        case regular
        /// Only the newest event of each author.
        case replaceable
        /// None: events are passed on, not kept.
        case ephemeral
        /// Only the newest event of each author and `d` tag.
        case addressable

        var testDescription: String {
            "\(self)"
        }
    }

    /// A named kind, the number its NIP gives it, and how relays keep its events.
    struct Row: Sendable, CustomTestStringConvertible {
        let kind: Event.Kind
        let number: Int
        let keeping: Keeping

        var testDescription: String {
            "\(number), \(keeping)"
        }
    }

    /// Each named kind.
    static let table: [Row] = [
        Row(kind: .metadata, number: 0, keeping: .replaceable),
        Row(kind: .textNote, number: 1, keeping: .regular),
        Row(kind: .followList, number: 3, keeping: .replaceable),
        Row(kind: .deletion, number: 5, keeping: .regular),
        Row(kind: .reaction, number: 7, keeping: .regular),
        Row(kind: .seal, number: 13, keeping: .regular),
        Row(kind: .directMessage, number: 14, keeping: .regular),
        Row(kind: .requestToVanish, number: 62, keeping: .regular),
        Row(kind: .giftWrap, number: 1059, keeping: .regular),
        Row(kind: .report, number: 1984, keeping: .regular),
        Row(kind: .label, number: 1985, keeping: .regular),
        Row(kind: .muteList, number: 10000, keeping: .replaceable),
        Row(kind: .relayList, number: 10002, keeping: .replaceable),
        Row(kind: .bookmarks, number: 10003, keeping: .replaceable),
        Row(kind: .directMessageRelays, number: 10050, keeping: .replaceable),
        Row(kind: .challengeResponse, number: 22242, keeping: .ephemeral),
        Row(kind: .blobAuthorization, number: 24242, keeping: .ephemeral),
        Row(kind: .httpAuthorization, number: 27235, keeping: .ephemeral),
        Row(kind: .applicationData, number: 30078, keeping: .addressable),
        Row(kind: .classifiedListing, number: 30402, keeping: .addressable),
        Row(kind: .inactiveClassifiedListing, number: 30403, keeping: .addressable)
    ]

    @Test(arguments: table)
    func eachNamedKindHasItsNIPsNumberAndClass(_ row: Row) {
        #expect(row.kind.rawValue == row.number)
        #expect(row.kind.isReplaceable == (row.keeping == .replaceable))
        #expect(row.kind.isEphemeral == (row.keeping == .ephemeral))
        #expect(row.kind.isAddressable == (row.keeping == .addressable))
    }

    @Test func noTwoNamesShareANumber() {
        let numbers = Self.table.map(\.number)
        #expect(Set(numbers).count == numbers.count)
    }

    @Test(arguments: [
        (2, Keeping.regular), (9_999, .regular), (10_000, .replaceable), (19_999, .replaceable),
        (20_000, .ephemeral), (29_999, .ephemeral), (30_000, .addressable), (30_023, .addressable),
        (39_999, .addressable), (40_000, .regular), (65_535, .regular)
    ])
    func aKindsClassComesFromItsRange(number: Int, keeping: Keeping) {
        let kind = Event.Kind(rawValue: number)
        #expect(kind.isReplaceable == (keeping == .replaceable))
        #expect(kind.isEphemeral == (keeping == .ephemeral))
        #expect(kind.isAddressable == (keeping == .addressable))
    }
}
