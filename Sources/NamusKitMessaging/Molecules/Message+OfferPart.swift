import Foundation

extension Message.Offer {
    /// The kind of part a step of an offer travels as, unless the app names its own: `offer`.
    public static let defaultKind: Message.Part.Kind = {
        guard let kind = Message.Part.Kind(rawValue: "offer") else {
            preconditionFailure("\"offer\" is 5 bytes, with no white space or control character")
        }
        return kind
    }()

    /// Reads a step of an offer from the part a message carries; nil when the part is of another kind or version, or
    /// doesn't hold a step, so the message's text stands for it.
    ///
    /// It reads version 1 of the format alone, a payload of at most 1 KiB, and skips fields it doesn't know.
    ///
    /// - Parameters:
    ///   - part: The message's part.
    ///   - kind: The kind the app sends offers as: ``defaultKind`` unless it names its own.
    public init?(_ part: Message.Part, kind: Message.Part.Kind = Message.Offer.defaultKind) {
        guard part.kind == kind, part.version == Self.formatVersion,
              part.payload.count <= Self.maximumPayloadByteCount,
              let reader = try? RecordReader(part.payload),
              let offer = try? Self(reading: reader)
        else { return nil }
        self = offer
    }

    /// The step as a part, for a message whose text says what it does, for readers that don't know offers.
    ///
    /// ```swift
    /// let step = Message.Offer(id: Message.Offer.ID(), step: .make, amount: 450, currencyCode: "EUR")!
    /// try await messenger.send(Message.Body(text: "Offered €450", part: step.part()), in: chat.id)
    /// ```
    ///
    /// - Parameter kind: The kind the app sends offers as: ``defaultKind`` unless it names its own, which it then
    ///   gives the ``Messenger`` too.
    /// - Returns: A part of `kind`, version 1, whose payload is at most 1 KiB.
    public func part(kind: Message.Part.Kind = Message.Offer.defaultKind) -> Message.Part {
        var writer = RecordWriter()
        writer.append(Tag.id, id.rawValue)
        writer.append(Tag.step, step.formatValue)
        if let amount {
            writer.append(Tag.amount, amount.description)
        }
        writer.append(Tag.currency, currencyCode)
        if let subject {
            writer.append(Tag.subject, subject.rawValue)
        }
        if let expirationDate {
            // Whole seconds from 1970 on, as the step keeps it.
            writer.append(Tag.expiry, UInt64(exactly: expirationDate.timeIntervalSince1970) ?? .max)
        }
        guard let part = Message.Part(kind: kind, version: Self.formatVersion, payload: writer.encoded()) else {
            preconditionFailure("A step's payload, at most about 450 bytes, fits a part")
        }
        return part
    }
}

extension Message.Offer {
    /// The version of the format this kit writes and reads.
    static let formatVersion = 1

    /// The largest payload a reader takes, in bytes; any step this kit writes takes under half.
    static let maximumPayloadByteCount = 1_024

    private enum Tag {
        static let id: UInt64 = 1
        static let step: UInt64 = 2
        static let amount: UInt64 = 3
        static let currency: UInt64 = 4
        static let subject: UInt64 = 5
        static let expiry: UInt64 = 6
    }

    /// Reads a step from its records; nil when a field it needs is missing, or the step breaks a rule of steps.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when a field appears twice, or isn't the text or the number it
    ///   holds.
    private init?(reading reader: RecordReader) throws(MessagingError) {
        guard let id = try reader.string(Tag.id).flatMap(ID.init(rawValue:)),
              let step = try reader.number(Tag.step).flatMap(Step.init(formatValue:)),
              let currencyCode = try reader.string(Tag.currency)
        else { return nil }
        var amount: Decimal?
        if let text = try reader.string(Tag.amount) {
            guard let read = Self.amount(from: text) else { return nil }
            amount = read
        }
        var subject: Conversation.Subject?
        if let text = try reader.string(Tag.subject) {
            guard let read = Conversation.Subject(rawValue: text) else { return nil }
            subject = read
        }
        let expirationDate = try reader.number(Tag.expiry).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        self.init(
            id: id, step: step, amount: amount, currencyCode: currencyCode, subject: subject,
            expirationDate: expirationDate
        )
    }

    /// The amount `text` writes as plain decimal digits, with a point only between two of them, as `Decimal` writes
    /// it in the POSIX locale; nil for any other text.
    private static func amount(from text: String) -> Decimal? {
        let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
        let runs = text.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        guard (1...2).contains(runs.count), runs.allSatisfy({ !$0.isEmpty && $0.allSatisfy { digits.contains($0) } })
        else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }
}

extension Message.Offer.Step {
    /// The step's number in the format.
    fileprivate var formatValue: UInt64 {
        switch self {
        case .make: 1
        case .counter: 2
        case .accept: 3
        case .decline: 4
        case .withdraw: 5
        }
    }

    /// The step the format numbers `value`; nil for a number it doesn't give a step.
    fileprivate init?(formatValue value: UInt64) {
        switch value {
        case 1: self = .make
        case 2: self = .counter
        case 3: self = .accept
        case 4: self = .decline
        case 5: self = .withdraw
        default: return nil
        }
    }
}
