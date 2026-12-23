import Foundation
import NamusKitCore
import NamusKitUI

extension MessageRecord {
    /// One step of an offer between two people, as the chat screens read it: one side names an amount, and the other
    /// accepts it, declines it, or counters with an amount of its own, until one of them accepts or declines, the side
    /// that named the latest amount withdraws it, or it lapses.
    ///
    /// A message carries it in its ``Body/offer``, with the step's sentence as its words, the fallback every screen
    /// that can't draw the step shows. Every step of one offer carries the ``ID`` its first step was given, so the
    /// steps read as one offer. A step says only what one side did: whose turn it is and where the offer stands come
    /// from all its steps, in history order, through ``OfferProgress``.
    ///
    /// It keeps the rules a step keeps as it travels, however it's made: making, countering and accepting name an
    /// amount above zero, accepting the one it accepts; declining and withdrawing name none; the currency is an ISO
    /// 4217 code of three capital letters; and only a step that leaves the offer open, making or countering, may say
    /// when it lapses. Pure value code: it writes nothing to the log, and the kit's logs never write its amount or
    /// subject.
    ///
    /// ```swift
    /// let id = MessageRecord.Offer.ID()
    /// let opening = MessageRecord.Offer(id: id, step: .make, amount: 4_500, currencyCode: "INR")!
    /// let answer = MessageRecord.Offer(id: id, step: .counter, amount: 4_000, currencyCode: "INR")!
    /// ```
    public struct Offer: Sendable, Hashable {
        /// The offer this step belongs to.
        public let id: ID
        /// What this step does.
        public let step: OfferSummary.Step
        /// The amount, in ``currencyCode``'s main unit: what a make or a counter offers, or what an accept agrees to;
        /// nil for a decline or a withdrawal.
        public let amount: Decimal?
        /// The amount's currency, as an ISO 4217 code of three capital letters, such as "INR".
        public let currencyCode: String
        /// What the offer is about, when it isn't the conversation's own subject; nil for the conversation's own.
        public let subject: ConversationRecord.Subject?
        /// When an open make or counter lapses unanswered; nil when it doesn't.
        public let expirationDate: Date?

        /// Creates a step of an offer; nil when it breaks a rule of steps.
        ///
        /// - Parameters:
        ///   - id: The offer's identifier: a new one for a make that opens an offer, and that make's for every later
        ///     step.
        ///   - step: What this step does.
        ///   - amount: Above zero for a make, a counter or an accept; nil for a decline or a withdrawal.
        ///   - currencyCode: Three capital letters, A to Z.
        ///   - subject: What the offer is about; nil, the default, for the conversation's own subject.
        ///   - expirationDate: When an open make or counter lapses; nil, the default, for never, and for any other
        ///     step.
        public init?(
            id: ID,
            step: OfferSummary.Step,
            amount: Decimal?,
            currencyCode: String,
            subject: ConversationRecord.Subject? = nil,
            expirationDate: Date? = nil
        ) {
            guard Self.admits(amount, for: step),
                  Self.isCurrencyCode(currencyCode),
                  expirationDate == nil || Self.leavesOfferOpen(step)
            else { return nil }
            self.id = id
            self.step = step
            self.amount = amount
            self.currencyCode = currencyCode
            self.subject = subject
            self.expirationDate = expirationDate
        }

        /// Whether `step` may name `amount`: one above zero for a make, a counter or an accept, and none for the rest.
        private static func admits(_ amount: Decimal?, for step: OfferSummary.Step) -> Bool {
            switch step {
            case .make, .counter, .accept:
                guard let amount else { return false }
                return !amount.isNaN && amount > 0
            case .decline, .withdraw:
                return amount == nil
            }
        }

        /// Whether the offer is still open after `step`: after a make or a counter, which wait for an answer.
        static func leavesOfferOpen(_ step: OfferSummary.Step) -> Bool {
            switch step {
            case .make, .counter: true
            case .accept, .decline, .withdraw: false
            }
        }

        /// Whether `code` is three capital letters, A to Z.
        private static func isCurrencyCode(_ code: String) -> Bool {
            code.utf8.count == 3 && code.utf8.allSatisfy { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) }
        }
    }
}

extension MessageRecord.Offer {
    /// What one offer is known by: the identifier its first step was given, which every later step carries.
    ///
    /// It travels with each step, so it holds 1 to 128 bytes of UTF-8. It's compared and handed back, never shown,
    /// and a log writes it only redacted.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text: 1 to 128 bytes of UTF-8.
        public let rawValue: String

        /// Creates a new, random identifier, for the first step of an offer made on this device.
        public init() {
            self = .random()
        }

        /// Creates an identifier from its text, as one that came from elsewhere; nil for empty text, or text
        /// longer than 128 bytes of UTF-8.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }
}
