import Foundation
import Testing
@testable import NamusKitMessaging

/// How a step of an offer travels: as a part of the offer's kind, version 1, whose payload is TLV records, read only
/// by a reader of that kind and version, so any other reader shows the message's text.
struct MessageOfferPartTests {
    static let id = Message.Offer.ID("o1")

    /// A counter with every field: the ID, the step, the amount, the currency, a subject and an expiry.
    static let counter = Message.Offer(
        id: id, step: .counter, amount: Decimal(string: "4500.5"), currencyCode: "EUR",
        subject: Conversation.Subject("item-7"), expirationDate: Date(timeIntervalSince1970: 1_800_000_000)
    )!

    /// The counter's payload, written out by hand from the format's table.
    static let counterPayload: [UInt8] = [
        0x01, 0x02, 0x6F, 0x31, // 1 ID: "o1"
        0x02, 0x01, 0x02, // 2 step: 2, counter
        0x03, 0x06, 0x34, 0x35, 0x30, 0x30, 0x2E, 0x35, // 3 amount: "4500.5"
        0x04, 0x03, 0x45, 0x55, 0x52, // 4 currency: "EUR"
        0x05, 0x06, 0x69, 0x74, 0x65, 0x6D, 0x2D, 0x37, // 5 subject: "item-7"
        0x06, 0x05, 0x80, 0xA4, 0xA7, 0xDA, 0x06, // 6 expiry: 1,800,000,000 seconds since 1970
    ]

    /// A record: `tag`, the value's length as a LEB128 varint, and the value, of fewer than 16,384 bytes.
    static func record(_ tag: UInt8, _ value: [UInt8]) -> [UInt8] {
        let count = value.count
        let length = count < 128 ? [UInt8(count)] : [UInt8(0x80 | (count & 0x7F)), UInt8(count >> 7)]
        return [tag] + length + value
    }

    /// A record of `text`'s UTF-8.
    static func record(_ tag: UInt8, _ text: String) -> [UInt8] {
        record(tag, Array(text.utf8))
    }

    /// An offer's first two records, its ID "o1" and its `step`.
    static func opening(step: UInt8) -> [UInt8] {
        record(1, "o1") + record(2, [step])
    }

    /// A part of the offer's kind, version 1, holding `payload`.
    static func offerPart(_ payload: [UInt8]) throws -> Message.Part {
        try #require(Message.Part(kind: Message.Offer.defaultKind, version: 1, payload: Data(payload)))
    }

    // MARK: The format

    @Test("A step travels as a part of kind \"offer\", version 1, in the format the table gives")
    func partIsInTheDocumentedFormat() throws {
        let part = Self.counter.part()

        #expect(part.kind == Message.Part.Kind(rawValue: "offer"))
        #expect(part.kind == Message.Offer.defaultKind)
        #expect(part.version == 1)
        #expect(part.payload == Data(Self.counterPayload))

        let decline = try #require(Message.Offer(id: Self.id, step: .decline, amount: nil, currencyCode: "EUR"))
        let declinePayload: [UInt8] = [0x01, 0x02, 0x6F, 0x31, 0x02, 0x01, 0x04, 0x04, 0x03, 0x45, 0x55, 0x52]
        #expect(decline.part().payload == Data(declinePayload))
    }

    @Test(
        "Every step reads back as it was made, in the kit's kind or the app's own",
        arguments: [
            counter,
            Message.Offer(id: Message.Offer.ID(), step: .make, amount: 450, currencyCode: "XTS")!,
            Message.Offer(id: id, step: .accept, amount: Decimal(string: "0.000001"), currencyCode: "EUR")!,
            Message.Offer(
                id: id, step: .make, amount: Decimal(string: "123456789012345678901234567890"),
                currencyCode: "EUR", expirationDate: .distantFuture
            )!,
            Message.Offer(id: id, step: .decline, amount: nil, currencyCode: "EUR")!,
            Message.Offer(
                id: id, step: .withdraw, amount: nil, currencyCode: "EUR", subject: Conversation.Subject("s")
            )!,
        ],
        [Message.Offer.defaultKind, Message.Part.Kind(rawValue: "com.example.bid")!]
    )
    func partRoundTrips(offer: Message.Offer, kind: Message.Part.Kind) {
        let part = offer.part(kind: kind)

        #expect(part.kind == kind)
        #expect(Message.Offer(part, kind: kind) == offer)
    }

    // MARK: Other readers

    @Test("A part of another version or kind isn't read as an offer, so the message's text stands")
    func unknownVersionKeepsText() throws {
        let payload = Data(Self.counterPayload)
        let laterVersion = try #require(Message.Part(kind: Message.Offer.defaultKind, version: 2, payload: payload))
        let bid = try #require(Message.Part.Kind(rawValue: "com.example.bid"))
        let otherKind = try #require(Message.Part(kind: bid, version: 1, payload: payload))
        let body = Message.Body(text: "Countered with 4,500.50", part: laterVersion)

        #expect(Message.Offer(laterVersion) == nil)
        #expect(Message.Offer(otherKind) == nil)
        #expect(Message.Offer(Self.counter.part(), kind: bid) == nil)
        #expect(Message.Offer(otherKind, kind: bid) == Self.counter)
        #expect(body.text == "Countered with 4,500.50")
        #expect(body.part == laterVersion)
    }

    @Test("Tags the format doesn't know are skipped, so a later writer can add fields")
    func unknownTagSkipped() throws {
        // Tag 7 with two bytes, and tag 200, a tag of two bytes, with one.
        let part = try Self.offerPart(Self.counterPayload + [0x07, 0x02, 0xAB, 0xCD] + [0xC8, 0x01, 0x01, 0x00])

        #expect(Message.Offer(part) == Self.counter)
    }

    @Test("A payload over 1 KiB isn't read, though a part could carry it")
    func oversizeRefused() throws {
        /// The counter, with tag 9 holding as many bytes as take its payload to `byteCount`; its length takes two.
        func padded(to byteCount: Int) throws -> Message.Part {
            let fill = byteCount - Self.counterPayload.count - 3
            let part = try Self.offerPart(Self.counterPayload + Self.record(9, [UInt8](repeating: 0, count: fill)))
            try #require(part.payload.count == byteCount)
            return part
        }

        #expect(Message.Offer(try padded(to: 1_024)) == Self.counter)
        #expect(Message.Offer(try padded(to: 1_025)) == nil)
    }

    /// Payloads that break the format, or a rule of steps.
    static let malformedPayloads: [[UInt8]] = [
        // Not records at all.
        [0x01, 0x05, 0x6F],
        // No ID, an empty one, or the ID twice.
        record(2, [1]) + record(3, "5") + record(4, "EUR"),
        record(1, "") + record(2, [1]) + record(3, "5") + record(4, "EUR"),
        record(1, "o1") + opening(step: 1) + record(3, "5") + record(4, "EUR"),
        // No step, or a step of 0 or 6, which the format doesn't number.
        record(1, "o1") + record(3, "5") + record(4, "EUR"),
        opening(step: 0) + record(3, "5") + record(4, "EUR"),
        opening(step: 6) + record(3, "5") + record(4, "EUR"),
        // No currency, or one in lower case.
        opening(step: 1) + record(3, "5"),
        opening(step: 1) + record(3, "5") + record(4, "eur"),
        // A make with no amount, and a decline that names one.
        opening(step: 1) + record(4, "EUR"),
        opening(step: 4) + record(3, "5") + record(4, "EUR"),
        // An empty subject.
        opening(step: 1) + record(3, "5") + record(4, "EUR") + record(5, ""),
        // A decline that lapses.
        opening(step: 4) + record(4, "EUR") + record(6, [1]),
    ]

    @Test("A payload that breaks the format, or a rule of steps, isn't read as an offer", arguments: malformedPayloads)
    func malformedPayloadRefused(payload: [UInt8]) throws {
        #expect(Message.Offer(try Self.offerPart(payload)) == nil)
    }

    @Test(
        "An amount is plain decimal digits, with a point only between them, and above zero",
        arguments: [
            "", "1e3", "-5", "+5", "1,5", ".5", "5.", "1.2.3", " 5", "5 ", "٣", "0", "0.00", "NaN",
            // More than a Decimal holds.
            String(repeating: "9", count: 200),
        ]
    )
    func amountIsPlainDecimalDigits(refused: String) throws {
        let part = try Self.offerPart(Self.opening(step: 1) + Self.record(3, refused) + Self.record(4, "EUR"))
        let half = try Self.offerPart(Self.opening(step: 1) + Self.record(3, "0.5") + Self.record(4, "EUR"))

        #expect(Message.Offer(part) == nil)
        #expect(Message.Offer(half) == Message.Offer(id: Self.id, step: .make, amount: 0.5, currencyCode: "EUR"))
    }
}
