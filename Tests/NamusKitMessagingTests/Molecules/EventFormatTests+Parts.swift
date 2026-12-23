import Foundation
import NamusKitWire
import Testing
@testable import NamusKitMessaging

// MARK: Parts

extension EventFormatTests {
    /// A part an app defines: an offer, in the second version of its format.
    static let offer = Message.Part.offer(version: 2, 0, 1, 2, 255)

    @Test func partRoundTrips() throws {
        let message = Event(
            id: "m-1", group: nil, date: startDate,
            content: .message(Message.Body(text: "Offered 500", part: Self.offer), inReplyTo: nil)
        )
        let edit = Event.change(.edit(Message.ID("m-1"), text: "Offered 450", part: Self.offer))

        #expect(try Event(decoding: message.encoded()) == message)
        #expect(try Event(decoding: edit.encoded()) == edit)
    }

    @Test func eventWithoutPartReadsAsBefore() throws {
        let message = Event.message("Hello")
        let edit = Event.change(.edit(Message.ID("m-1"), text: "Hello again"))

        // Nothing is written for a part that isn't there, so the bytes are those an earlier version wrote.
        #expect(try !Self.tags(of: message).contains(12))
        #expect(try !Self.tags(of: edit).contains(12))
        #expect(try Event(decoding: message.encoded()) == message)
        #expect(try Event(decoding: edit.encoded()) == edit)
    }

    @Test func textAloneStandsWhenPartIsSkipped() throws {
        let message = Event(
            id: "m-1", group: nil, date: startDate,
            content: .message(Message.Body(text: "Offered 500", part: Self.offer), inReplyTo: nil)
        )
        let edit = Event.change(.edit(Message.ID("m-1"), text: "Offered 450", part: Self.offer))

        // What a reader that skips the part takes in: the text that stands for it.
        let messageText = try Event(decoding: Self.removing(tag: 12, from: message))
        let editText = try Event(decoding: Self.removing(tag: 12, from: edit))
        #expect(messageText.content == .message(Message.Body(text: "Offered 500"), inReplyTo: nil))
        #expect(editText.content == .edit(Message.ID("m-1"), text: "Offered 450"))
    }

    @Test func oversizePartMalformed() throws {
        let payload = Data(count: Message.Part.maximumPayloadByteCount + 1)
        let part = TLVRecord(tag: 12, value: Self.partRecords(kind: "com.example.offer", version: 1, payload: payload))
        #expect(throws: MessagingError.malformedPayload) {
            try Event(decoding: Self.adding([part], to: Event.message("Offered 500")))
        }
        #expect(Message.Part(kind: Self.offer.kind, version: 1, payload: payload) == nil)
    }

    @Test func versionZeroMalformed() throws {
        let part = TLVRecord(tag: 12, value: Self.partRecords(kind: "com.example.offer", version: 0, payload: Data()))
        #expect(throws: MessagingError.malformedPayload) {
            try Event(decoding: Self.adding([part], to: Event.message("Offered 500")))
        }
        #expect(Message.Part(kind: Self.offer.kind, version: 0, payload: Data()) == nil)
    }

    @Test(arguments: ["", "an offer", "tab\tkind", "line\nkind", String(repeating: "k", count: 65)])
    func badKindMalformed(kind: String) throws {
        let part = TLVRecord(tag: 12, value: Self.partRecords(kind: kind, version: 1, payload: Data()))
        #expect(throws: MessagingError.malformedPayload) {
            try Event(decoding: Self.adding([part], to: Event.message("Offered 500")))
        }
        #expect(Message.Part.Kind(rawValue: kind) == nil)
    }

    @Test func aPartNeedsTextToStandForIt() throws {
        let blank = Event(
            id: "m-1", group: nil, date: startDate,
            content: .message(Message.Body(text: " ", part: Self.offer), inReplyTo: nil)
        )
        #expect(throws: MessagingError.malformedPayload) { try Event(decoding: blank.encoded()) }
        #expect(Message.Body(text: " ", attachments: [Message.Attachment(reference: "k", contentType: "image/png")],
                             part: Self.offer).isEmpty)
    }

    // MARK: Helpers

    /// A part's records, as the wire carries them, whatever they hold.
    static func partRecords(kind: String, version: UInt64, payload: Data) -> Data {
        var writer = RecordWriter()
        writer.append(1, kind)
        writer.append(2, version)
        writer.append(3, payload)
        return writer.encoded()
    }

    /// The tags of `event`'s records.
    static func tags(of event: Event) throws -> [UInt64] {
        try TLVFormat.leb128.decode(payload(of: event)).map(\.tag)
    }

    /// `event`'s bytes without its records under `tag`, as a reader that skips them sees it.
    static func removing(tag: UInt64, from event: Event) throws -> Data {
        let records = try TLVFormat.leb128.decode(payload(of: event)).filter { $0.tag != tag }
        return try EnvelopeFormat<Event.Version>().encode(TLVFormat.leb128.encode(records), version: .first)
    }

    /// The records of `event`'s bytes, out of their envelope.
    private static func payload(of event: Event) throws -> Data {
        guard case .known(_, let payload) = try EnvelopeFormat<Event.Version>().decode(event.encoded()) else {
            throw MessagingError.unsupportedVersion
        }
        return payload
    }
}
