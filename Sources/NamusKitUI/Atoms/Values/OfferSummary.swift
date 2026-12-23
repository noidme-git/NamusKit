import SwiftUI

/// One step of an offer between two people, as a conversation shows it: an amount offered, countered, accepted,
/// declined or withdrawn, where the offer stands, whose step it is and how the person may answer now.
///
/// The app passes everything as its own record of the offer has it, worked out from every step in the conversation,
/// in order, by its rules: the kit keeps no record and works out no turn, expiry or round of its own. An ``OfferCard``
/// shows a step that makes or counters an offer, with the answers that apply to it as it stands; an answer itself
/// travels as its message text, ``fallbackText(for:price:locale:)``, which any chat sends with the step.
///
/// ```swift
/// OfferSummary(
///     id: offer.id,
///     step: .counter,
///     price: Price(amount: 4_500, currencyCode: "INR"),
///     state: .open,
///     isFromYou: false,
///     responses: negotiation.answers(for: me),
///     expirationDate: offer.expirationDate
/// )
/// ```
public struct OfferSummary: Sendable, Equatable, Identifiable {
    /// What a step does to the offer.
    public enum Step: Sendable, Hashable, CaseIterable {
        /// Makes the offer: the first amount.
        case make
        /// Answers it with another amount.
        case counter
        /// Says yes to the latest amount, which ends the offer.
        case accept
        /// Says no, which ends the offer.
        case decline
        /// Takes back the person's own amount while it waits for an answer, which ends the offer.
        case withdraw
    }

    /// Where the offer stands, as of this step.
    public enum State: Sendable, Hashable, CaseIterable {
        /// It waits for an answer.
        case open
        /// A later step answered it with another amount.
        case countered
        /// The other side said yes.
        case accepted
        /// The other side said no.
        case declined
        /// The side that made it took it back.
        case withdrawn
        /// It ran out before anyone answered it.
        case expired
    }

    /// The offer's identifier, the same on every step of one offer. The kit's logs write it only redacted.
    public var id: String
    /// What this step does.
    public var step: Step
    /// The amount this step names: the one offered or countered, or the one accepted, declined or withdrawn.
    public var price: Price
    /// Where the offer stands, as of this step.
    public var state: State
    /// Whether the person using the app took this step.
    public var isFromYou: Bool
    /// The answers the person may give now, as the app's rules allow, such as no counter past a last round. A view
    /// offers those that apply to the step as it stands: accepting, countering or declining the other side's open step,
    /// withdrawing the person's own.
    public var responses: [Step]
    /// When an open step lapses, as the app knows it; nil for no limit. The app moves it to ``State/expired``.
    public var expirationDate: Date?
    /// What the offer is about, in the app's words, where the conversation is about more than one thing; nil where the
    /// conversation's own subject says it.
    public var subject: Text?

    /// Creates one step of an offer.
    ///
    /// - Parameters:
    ///   - id: The offer's identifier, the same on each of its steps.
    ///   - step: What this step does.
    ///   - price: The amount it names.
    ///   - state: Where the offer stands, as of this step.
    ///   - isFromYou: Whether the person using the app took it. It has no default, so no step is shown as the wrong
    ///     side's by accident.
    ///   - responses: The answers the person may give now; every answer by default, narrowed by a view to those that
    ///     apply.
    ///   - expirationDate: When an open step lapses; none by default.
    ///   - subject: What the offer is about, in the app's words; none by default, for the conversation's own subject.
    public init(
        id: String,
        step: Step,
        price: Price,
        state: State,
        isFromYou: Bool,
        responses: [Step] = [.accept, .counter, .decline, .withdraw],
        expirationDate: Date? = nil,
        subject: Text? = nil
    ) {
        self.id = id
        self.step = step
        self.price = price
        self.state = state
        self.isFromYou = isFromYou
        self.responses = responses
        self.expirationDate = expirationDate
        self.subject = subject
    }
}
