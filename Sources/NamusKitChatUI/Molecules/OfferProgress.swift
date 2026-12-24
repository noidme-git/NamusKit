import Foundation
import NamusKitCore
import NamusKitUI

/// Where each offer in a conversation stands: its steps folded by offer, in history order, into whose turn it is, the
/// latest amount, and whether it was accepted, declined, withdrawn or lapsed by a given date.
///
/// The rules are turn-taking alone, the same for any app:
///
/// - A make opens an offer, under a new identifier. Its maker named the latest amount.
/// - The side that didn't name the latest amount may accept it, counter it with another, or decline. The first to
///   answer becomes the offer's other side, so in a group only those two take steps from then on.
/// - The side that named the latest amount may withdraw it.
/// - Accepting, declining and withdrawing end the offer, and so does its expiry: an open make or counter lapses at the
///   date it names, measured against each later step's place in history and, at the end, against the date given.
/// - A step out of turn, after the end, for an offer whose make isn't among the messages, in another currency, or
///   accepting another amount than the latest, changes nothing. It's in ``ignored``, so the code that folds can log it
///   by its kind.
///
/// In a direct conversation, the person's own step that failed to send counts for nothing, as the other side never got
/// it. In a group it counts: a failed message there may have reached the offer's other side and missed someone else,
/// and sending it again goes only to those it missed. A deleted step counts for nothing either. Only the messages
/// given are folded: ``ConversationModel`` folds those it shows, the pages read so far, so a step whose make is on an
/// older page is an unknown offer until that page is read.
///
/// An app's own rules, such as a marketplace's last round, narrow the answers further: ``ConversationModel`` takes
/// them as its offer policy. Pure value code: it writes nothing to the log, and the model logs what it ignores.
///
/// ```swift
/// let progress = OfferProgress(messages, in: conversation.kind, at: now)
/// if let offer = progress.negotiation(step.id), offer.isOpen {
///     offer.responses(for: me)   // [.accept, .counter, .decline] on their turn, [.withdraw] on the person's own
/// }
/// ```
public struct OfferProgress: Sendable, Hashable {
    /// How an offer ended.
    public enum Outcome: Sendable, Hashable, CaseIterable {
        /// The other side said yes to the latest amount.
        case accepted
        /// The other side said no.
        case declined
        /// The side that named the latest amount took it back.
        case withdrawn
        /// It lapsed before anyone answered it.
        case expired
    }

    /// One offer as its steps so far leave it.
    public struct Negotiation: Sendable, Hashable, Identifiable {
        /// The offer's identifier, the one every step carries.
        public let id: MessageRecord.Offer.ID
        /// Who made it.
        public let opener: PersonID
        /// Who answered it first, the offer's other side; nil until someone answers it.
        public internal(set) var counterparty: PersonID?
        /// Who named the latest amount: the opener, or whoever countered last.
        public internal(set) var bidder: PersonID
        /// The latest amount named, in ``currencyCode``'s main unit.
        public internal(set) var amount: Decimal
        /// The offer's currency, as every step names it.
        public let currencyCode: String
        /// What the offer is about, as its make says, when it isn't the conversation's own subject; nil for the
        /// conversation's own.
        public let subject: ConversationRecord.Subject?
        /// When the latest amount lapses unanswered; nil when it doesn't.
        public internal(set) var expirationDate: Date?
        /// How it ended; nil while it's open.
        public internal(set) var outcome: Outcome?
        /// The messages that named an amount, the make and each counter, in history order.
        var bids: [MessageRecord.Key]

        /// How many amounts were named: the make and each counter.
        public var bidCount: Int {
            bids.count
        }

        /// Whether it's still open, waiting for an answer.
        public var isOpen: Bool {
            outcome == nil
        }

        /// The steps `person` may take now, by turn-taking alone, in the order an offer's card lists them: on the
        /// other side's latest amount, accept, counter and decline; on their own, withdraw; none once it ended, nor
        /// for someone who isn't one of its two sides.
        public func responses(for person: PersonID) -> [OfferSummary.Step] {
            guard isOpen else { return [] }
            if person == bidder { return [.withdraw] }
            return mayAnswer(person) ? [.accept, .counter, .decline] : []
        }

        /// The steps `person` may take now, by turn-taking, narrowed to those `policy` allows, in turn-taking's
        /// order: the policy hides a step, never adds one, and isn't asked once the offer ended.
        func responses(
            for person: PersonID,
            narrowedBy policy: (Negotiation, PersonID) -> [OfferSummary.Step]
        ) -> [OfferSummary.Step] {
            let turn = responses(for: person)
            guard !turn.isEmpty else { return [] }
            let allowed = Set(policy(self, person))
            return turn.filter(allowed.contains)
        }

        /// Whether `person` may answer the latest amount: anyone but its bidder until someone answers, and then only
        /// the offer's two sides.
        func mayAnswer(_ person: PersonID) -> Bool {
            guard person != bidder else { return false }
            guard let counterparty else { return true }
            return person == opener || person == counterparty
        }
    }

    /// A step that changed nothing, and why: for the code that folds to log by its kind.
    public struct IgnoredStep: Sendable, Hashable {
        /// The message that carries the step.
        public let message: MessageRecord.Key
        /// What the step tried to do.
        public let step: OfferSummary.Step
        /// Why it changed nothing.
        public let reason: Reason

        /// Creates the record of a step that changed nothing.
        ///
        /// - Parameters:
        ///   - message: The message that carries it.
        ///   - step: What it tried to do.
        ///   - reason: Why it changed nothing.
        public init(message: MessageRecord.Key, step: OfferSummary.Step, reason: Reason) {
            self.message = message
            self.step = step
            self.reason = reason
        }
    }

    /// The conversation's offers, in the order they opened.
    public private(set) var negotiations: [Negotiation] = []
    /// The steps that changed nothing, in history order.
    public private(set) var ignored: [IgnoredStep] = []

    /// Folds the offer steps among `messages`, which are in history order, as they stand at `date`.
    ///
    /// Messages without an offer, deleted ones, and, in a direct conversation, the person's own that failed to send
    /// are passed over.
    ///
    /// - Parameters:
    ///   - messages: A conversation's messages, in history order.
    ///   - kind: Whether the conversation is direct or a group's, which decides whether a failed step reached nobody.
    ///   - date: The time now, by the app's injected clock, for the offers that lapse.
    public init(_ messages: [MessageRecord], in kind: ConversationRecord.Kind, at date: Date) {
        var positions: [MessageRecord.Offer.ID: Int] = [:]
        for message in messages where !message.isDeleted && !message.reachedNobody(in: kind) {
            guard let step = message.body.offer else { continue }
            if step.step == .make {
                open(step, by: message, positions: &positions)
            } else if let position = positions[step.id] {
                if let reason = Self.apply(step, of: message, to: &negotiations[position]) {
                    ignored.append(IgnoredStep(message: message.key, step: step.step, reason: reason))
                }
            } else {
                ignored.append(IgnoredStep(message: message.key, step: step.step, reason: .unknownOffer))
            }
        }
        for index in negotiations.indices {
            Self.lapse(&negotiations[index], at: date)
        }
    }

    /// No offers: where things stand while no messages are shown.
    init() {}

    /// The offer with `id`, or nil when none of the messages opened it.
    public func negotiation(_ id: MessageRecord.Offer.ID) -> Negotiation? {
        negotiations.first { $0.id == id }
    }

    /// What an offer's card shows for `message`: the step it carries, where its offer stands, whether `person` took
    /// it, and the answers they may give now.
    ///
    /// Only a step that names an amount and was folded, a make or a counter, has a card. Its offer stands open on the
    /// latest amount, countered on an earlier one, and as the offer ended on the latest once it ended. The answers are
    /// those turn-taking gives `person` on the latest amount of an open offer, narrowed to those `policy` allows, in
    /// turn-taking's order: a policy hides an answer, never adds one. An answer step, a step that changed nothing, a
    /// deleted message and, in a direct conversation, the person's own that failed to send have none, and show as
    /// their words.
    ///
    /// - Parameters:
    ///   - message: A message among those folded.
    ///   - person: The person viewing, whom the answers are for.
    ///   - policy: The answers the app's rules allow `person` on an offer as it stands; turn-taking's by default.
    /// - Returns: The card's summary, or nil for a message with no card.
    public func summary(
        of message: MessageRecord,
        for person: PersonID,
        policy: (Negotiation, PersonID) -> [OfferSummary.Step] = { $0.responses(for: $1) }
    ) -> OfferSummary? {
        guard !message.isDeleted,
              let step = message.body.offer,
              let amount = step.amount,
              let offer = negotiation(step.id),
              offer.bids.contains(message.key)
        else { return nil }
        let isLatest = offer.bids.last == message.key
        let state: OfferSummary.State = isLatest ? offer.outcome.map(\.state) ?? .open : .countered
        let responses = isLatest ? offer.responses(for: person, narrowedBy: policy) : []
        return OfferSummary(
            id: step.id.rawValue,
            step: step.step,
            price: Price(amount: amount, currencyCode: step.currencyCode),
            state: state,
            isFromYou: message.direction == .outgoing,
            responses: responses,
            expirationDate: step.expirationDate
        )
    }

    /// The earliest date an open offer lapses, or nil when none does: when its progress changes with no new step.
    public var nextExpirationDate: Date? {
        negotiations.filter(\.isOpen).compactMap(\.expirationDate).min()
    }

    // MARK: Folding

    /// Opens the offer `step` makes, unless one with its identifier is open already.
    private mutating func open(
        _ step: MessageRecord.Offer,
        by message: MessageRecord,
        positions: inout [MessageRecord.Offer.ID: Int]
    ) {
        guard positions[step.id] == nil, let amount = step.amount else {
            ignored.append(IgnoredStep(message: message.key, step: .make, reason: .outOfTurn))
            return
        }
        positions[step.id] = negotiations.count
        negotiations.append(Negotiation(
            id: step.id,
            opener: message.key.author,
            counterparty: nil,
            bidder: message.key.author,
            amount: amount,
            currencyCode: step.currencyCode,
            subject: step.subject,
            expirationDate: step.expirationDate,
            outcome: nil,
            bids: [message.key]
        ))
    }

    /// Applies an answer to `offer`; why it changed nothing, or nil when it applied.
    private static func apply(
        _ step: MessageRecord.Offer,
        of message: MessageRecord,
        to offer: inout Negotiation
    ) -> IgnoredStep.Reason? {
        lapse(&offer, at: message.historyDate)
        guard offer.isOpen else { return .afterEnd }
        guard step.currencyCode == offer.currencyCode else { return .mismatched }
        return answer(step, of: message, to: &offer)
    }

    /// Applies an answer to `offer`, open and in the offer's currency, by its turn; why it changed nothing, or nil
    /// when it applied.
    private static func answer(
        _ step: MessageRecord.Offer,
        of message: MessageRecord,
        to offer: inout Negotiation
    ) -> IgnoredStep.Reason? {
        let author = message.key.author
        switch step.step {
        case .make:
            return .outOfTurn
        case .counter:
            guard offer.mayAnswer(author), let amount = step.amount else { return .outOfTurn }
            offer.counterparty = offer.counterparty ?? author
            offer.bidder = author
            offer.amount = amount
            offer.expirationDate = step.expirationDate
            offer.bids.append(message.key)
        case .accept:
            guard offer.mayAnswer(author) else { return .outOfTurn }
            guard step.amount == offer.amount else { return .mismatched }
            offer.counterparty = offer.counterparty ?? author
            offer.outcome = .accepted
        case .decline:
            guard offer.mayAnswer(author) else { return .outOfTurn }
            offer.counterparty = offer.counterparty ?? author
            offer.outcome = .declined
        case .withdraw:
            guard author == offer.bidder else { return .outOfTurn }
            offer.outcome = .withdrawn
        }
        return nil
    }

    /// Ends `offer` as lapsed when it's open and its latest amount's expiry is at or before `date`.
    private static func lapse(_ offer: inout Negotiation, at date: Date) {
        if offer.isOpen, let expiry = offer.expirationDate, expiry <= date {
            offer.outcome = .expired
        }
    }
}

extension OfferProgress.Outcome {
    /// Where an offer's latest amount stands once the offer ended this way.
    var state: OfferSummary.State {
        switch self {
        case .accepted: .accepted
        case .declined: .declined
        case .withdrawn: .withdrawn
        case .expired: .expired
        }
    }
}

extension OfferProgress.IgnoredStep {
    /// Why a step changed nothing.
    public enum Reason: Sendable, Hashable, CaseIterable {
        /// It wasn't its author's turn: an answer to their own amount, a withdrawal of the other side's, a step
        /// from someone who isn't one of the two sides, or a second make under one identifier.
        case outOfTurn
        /// The offer had ended, or lapsed, before it.
        case afterEnd
        /// Its offer's make isn't among the messages folded.
        case unknownOffer
        /// It names another currency than the offer's, or accepts another amount than the latest.
        case mismatched
    }
}
