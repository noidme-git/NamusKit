import Foundation
import NamusKitSync
import NamusKitWire
import Testing
@testable import NamusKitMessaging

struct EventFormatTests {
    private static let target = Message.ID("target-1")

    @Test(arguments: [
        Event.message("Hello"),
        Event(
            id: "m-2",
            group: "team",
            date: at(1.5),
            content: .message(
                Message.Body(text: "", attachments: [
                    Message.Attachment(
                        reference: "sha256:abc", contentType: "image/jpeg", byteCount: 1_024, name: "photo.jpg"
                    ),
                    Message.Attachment(reference: "k", contentType: "audio/mp4")
                ]),
                inReplyTo: target
            )
        ),
        Event.change(.edit(target, text: "Fixed")),
        Event.change(.deletion(target), group: "team"),
        Event.change(.reaction(target, emoji: "👍")),
        Event.change(.reaction(target, emoji: nil)),
        Event.receipt(.delivered, for: [target, Message.ID("other")]),
        Event.receipt(.read, for: [target])
    ])
    func everyKindReadsBack(event: Event) throws {
        #expect(try Event(decoding: event.encoded()) == event)
    }

    @Test func datesKeepWholeMilliseconds() throws {
        let event = Event.message("a", date: Date(timeIntervalSince1970: 1_800_000_000.123_9))
        let decoded = try Event(decoding: event.encoded())
        #expect(decoded.date == Date(timeIntervalSince1970: 1_800_000_000.123))
    }

    @Test func anUnknownKindReadsAsUnknown() throws {
        let bytes = try Event(id: "e", group: nil, date: startDate, content: .unknown(kind: 42)).encoded()
        #expect(try Event(decoding: bytes).content == .unknown(kind: 42))
    }

    @Test func fieldsOfALaterVersionAreSkipped() throws {
        let event = Event.message("Hello")
        let envelope = EnvelopeFormat<Event.Version>()
        guard case .known(_, let payload) = try envelope.decode(event.encoded()) else {
            Issue.record("Not version 1")
            return
        }
        let extra = try TLVFormat.leb128.encode([TLVRecord(tag: 99, value: Data("future".utf8))])
        let bytes = try envelope.encode(payload + extra, version: .first)

        #expect(try Event(decoding: bytes) == event)
    }

    @Test("A field a later version adds is skipped however often it appears, so it can be a list")
    func repeatedFieldsOfALaterVersionAreSkipped() throws {
        let event = Event.message("Hello")
        let extra = [TLVRecord(tag: 99, value: Data("a".utf8)), TLVRecord(tag: 99, value: Data("b".utf8))]
        #expect(try Event(decoding: Self.adding(extra, to: event)) == event)
    }

    @Test("A field read as one value that appears twice is malformed: neither value is picked")
    func aFieldGivenTwiceIsMalformed() throws {
        let event = Event.message("Hello", id: "m-1")
        let secondID = TLVRecord(tag: 2, value: Data("m-2".utf8))
        #expect(throws: MessagingError.malformedPayload) {
            try Event(decoding: Self.adding([secondID], to: event))
        }
        let delivery = TLVRecord(tag: 9, value: Data([1]))
        let receipt = Event.receipt(.delivered, for: [Self.target])
        #expect(throws: MessagingError.malformedPayload) {
            try Event(decoding: Self.adding([delivery], to: receipt))
        }
    }

    /// `event`'s bytes with `records` after its own.
    private static func adding(_ records: [TLVRecord], to event: Event) throws -> Data {
        let envelope = EnvelopeFormat<Event.Version>()
        guard case .known(_, let payload) = try envelope.decode(event.encoded()) else {
            throw MessagingError.unsupportedVersion
        }
        let extra = try TLVFormat.leb128.encode(records)
        return try envelope.encode(payload + extra, version: .first)
    }

    @Test func aLaterVersionIsUnsupported() throws {
        var bytes = try Event.message("a").encoded()
        bytes[bytes.startIndex] = 2
        #expect(throws: MessagingError.unsupportedVersion) { try Event(decoding: bytes) }
    }

    @Test(arguments: [
        Data(),
        Data([1]),
        Data([1, 0xFF]),
        Data([1, 2, 3, 4, 5])
    ])
    func bytesThatDoNotParseAreMalformed(bytes: Data) {
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: bytes) }
    }

    @Test func aMessageWithNothingToShowIsMalformed() throws {
        let bytes = try Event.message("   ").encoded()
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: bytes) }
    }

    @Test func anIDThatIsTooLongIsMalformed() throws {
        let bytes = try Event.message("a", id: String(repeating: "x", count: 129)).encoded()
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: bytes) }
    }

    @Test func aGroupIDThatIsTooLongIsMalformed() throws {
        let bytes = try Event.message("a", group: String(repeating: "g", count: 129)).encoded()
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: bytes) }
    }

    @Test func aReceiptForNothingOrTooMuchIsMalformed() throws {
        let empty = try Event(id: "r", group: nil, date: startDate, content: .receipt(.read, ids: [])).encoded()
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: empty) }

        let ids = (0...Event.maximumAcknowledgedCount).map { "id-\($0)" }
        let tooMany = try Event(id: "r", group: nil, date: startDate, content: .receipt(.read, ids: ids)).encoded()
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: tooMany) }
    }

    @Test func anOverlongReactionIsMalformed() throws {
        let bytes = try Event.change(.reaction(Self.target, emoji: String(repeating: "a", count: 65))).encoded()
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: bytes) }
    }

    @Test func anEditWithoutTextIsMalformed() throws {
        let bytes = try Event.change(.edit(Self.target, text: " ")).encoded()
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: bytes) }
    }

    @Test func anEventLargerThanAReaderTakesIsNotEncoded() {
        let text = String(repeating: "a", count: Event.maximumByteCount)
        #expect(throws: MessagingError.tooLarge) { try Event.message(text).encoded() }
    }

    @Test func onlyReceiptsGoUnacknowledged() {
        #expect(Event.message("a").isAcknowledged)
        #expect(Event.change(.deletion(Self.target)).isAcknowledged)
        #expect(!Event.receipt(.delivered, for: [Self.target]).isAcknowledged)
    }

    @Test func changesNameTheirTarget() {
        #expect(Event.change(.edit(Self.target, text: "a")).target == Self.target)
        #expect(Event.change(.reaction(Self.target, emoji: nil)).target == Self.target)
        #expect(Event.message("a").target == nil)
    }
}
