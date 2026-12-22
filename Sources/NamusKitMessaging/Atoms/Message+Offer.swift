import Foundation
import NamusKitCore

extension Message {
    /// One step of an offer made in a conversation: one side names an amount, and the other accepts it, declines it,
    /// or counters with an amount of its own, until one of them accepts or declines, or the side that named the latest
    /// amount withdraws it.
    ///
    /// Every step of one offer carries the ID its first step was given, so the steps read as one offer whatever order
    /// they arrive in. A step only says what one side did: whose turn it is, and whether the offer is still open, come
    /// from the steps the app holds, by its own rules.
    ///
    /// ```swift
    /// let opening = Message.Offer(id: Message.Offer.ID(), step: .make, amount: 450, currencyCode: "EUR")!
    /// let answer = Message.Offer(id: opening.id, step: .counter, amount: 400, currencyCode: "EUR")!
    /// ```
    ///
    /// Its rules hold however a step is made: making or countering names an amount above zero, accepting names the
    /// amount it accepts, and declining or withdrawing names none; the currency is an ISO 4217 code of three capital
    /// letters; and only a step that leaves the offer open, making or countering, may say when it lapses.
    public struct Offer: Sendable, Hashable {
        /// The offer this step belongs to.
        public let id: ID

        /// What this step does.
        public let step: Step

        /// The amount, in ``currencyCode``'s major unit: what a make or a counter offers, or what an accept agrees to;
        /// nil for a decline or a withdrawal.
        public let amount: Decimal?

        /// The amount's currency, as an ISO 4217 code of three capital letters, such as `EUR`.
        public let currencyCode: String

        /// What the offer is about, when it isn't the conversation's own subject; nil for the conversation's own.
        public let subject: Conversation.Subject?

        /// When an open make or counter lapses unanswered, to the whole second, and never before 1970; nil when it
        /// doesn't.
        public let expirationDate: Date?

        /// Creates a step of an offer; nil when it breaks a rule of steps.
        ///
        /// - Parameters:
        ///   - id: The offer's ID: a new one for a make that opens an offer, and that make's for every later step.
        ///   - step: What this step does.
        ///   - amount: Above zero for a make, a counter or an accept; nil for a decline or a withdrawal.
        ///   - currencyCode: Three capital letters, A to Z.
        ///   - subject: What the offer is about, or nil, the default, for the conversation's own subject.
        ///   - expirationDate: When an open make or counter lapses, or nil, the default, for never; nil for any other
        ///     step. It's kept to the whole second, rounded down, and a date before 1970 as 1970, as it travels.
        public init?(
            id: ID,
            step: Step,
            amount: Decimal?,
            currencyCode: String,
            subject: Conversation.Subject? = nil,
            expirationDate: Date? = nil
        ) {
            guard Self.admits(amount, for: step), Self.isCurrencyCode(currencyCode),
                  expirationDate == nil || step.leavesOfferOpen
            else { return nil }
            self.id = id
            self.step = step
            self.amount = amount
            self.currencyCode = currencyCode
            self.subject = subject
            self.expirationDate = expirationDate.map { date in
                Date(timeIntervalSince1970: max(0, date.timeIntervalSince1970.rounded(.down)))
            }
        }

        /// Whether `step` may name `amount`: one above zero for a make, a counter or an accept, and none for the rest.
        private static func admits(_ amount: Decimal?, for step: Step) -> Bool {
            switch step {
            case .make, .counter, .accept:
                guard let amount else { return false }
                return !amount.isNaN && amount > 0
            case .decline, .withdraw:
                return amount == nil
            }
        }

        /// Whether `code` is three capital letters, A to Z.
        private static func isCurrencyCode(_ code: String) -> Bool {
            code.utf8.count == 3 && code.utf8.allSatisfy { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) }
        }
    }
}

extension Message.Offer {
    /// What one offer is known by: the ID its first step was given, which every later step carries. It's 1 to
    /// 128 bytes of UTF-8, and coded as its text, checked as ``init(rawValue:)`` checks it.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a new, random identifier, for the first step of an offer made on this device.
        public init() {
            self = .random()
        }

        /// Creates an identifier from its text, as one that came from elsewhere; nil for empty text or text
        /// longer than 128 bytes of UTF-8.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// What one side does with an offer.
    public enum Step: Sendable, Hashable, CaseIterable {
        /// Opens the offer with an amount.
        case make
        /// Answers the latest amount with another one.
        case counter
        /// Agrees to the latest amount, which it names.
        case accept
        /// Turns the latest amount down, which ends the offer.
        case decline
        /// Takes back the latest amount its own side named, which ends the offer.
        case withdraw
    }
}

extension Message.Offer.Step {
    /// Whether the offer is still open after this step: after a make or a counter, which wait for an answer.
    var leavesOfferOpen: Bool {
        switch self {
        case .make, .counter: true
        case .accept, .decline, .withdraw: false
        }
    }
}
