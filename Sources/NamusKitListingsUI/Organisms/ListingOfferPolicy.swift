import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitListings
import NamusKitUI
import Synchronization

/// The offers of a conversation about a listing under the listing's rules: each offer step the conversation carries
/// reaches the ``NamusKitListings/ListingCenter``, which owns the offer and its rules, and each offer's card offers
/// only the answers those rules allow on the centre's offer.
///
/// - **The answers.** ``answers(to:by:)`` is the conversation model's offer policy: on an offer the centre holds, the
///   answers the centre's ``NamusKitListings/ListingCenter/policy`` gives the person now, through
///   ``NamusKitListings/ListingOffer/Negotiation/responses(to:by:at:)``. So there's no counter at the last round, no
///   answer past the answer window, and none on an offer the rules refused, such as one on a price that takes no
///   offers. An offer the centre doesn't hold, or holds at another amount or from another side than the conversation
///   shows, offers none: the two disagree, and the centre is the authority. The model offers only the answers
///   turn-taking gives too, so the policy hides answers, never adds one.
/// - **The steps.** ``receive(_:)`` takes the step a message carries to the centre, which works it out through the
///   rules, with the step's own date, so both phones that see the same steps hold the same offer. Pass each message
///   the conversation shows, as it comes, before the conversation shows it, so its card is laid out on the offer the
///   step made: those of each page loaded and each change saved. A step the person sent goes once it's sent, as the
///   other side gets it only then. The conversation must name each person by the ``NamusKitCore/PersonID`` the
///   listings backend names owners and buyers by, or the centre refuses their steps.
/// - **Offers held elsewhere.** It follows the centre's offers on the listing too, as a refresh brings them. An offer
///   only moves on, so a copy that has come further is never taken back by one that hasn't.
///
/// ```swift
/// let offers = ListingOfferPolicy(center: listings, listingID: listing.id, log: log)
/// let model = ConversationModel(conversationID: chat.id,
///                               service: ListingOfferFeed(base: conversations, offers: offers),
///                               people: people, offerPolicy: offers.answers, log: log)
/// ```
///
/// `ListingOfferFeed` is the app's own wrapper around its conversation service, which takes each message to
/// ``receive(_:)`` before the model gets it, as <doc:ChatsAboutListings> shows.
///
/// It logs under "listings-ui.offers": at info a step the centre took, at debug a step about another subject, and at
/// warning one refused, by the error's kind. The offer's identifier is redacted, and no amount is written.
public final class ListingOfferPolicy: Sendable {
    private let center: ListingCenter
    private let listingID: Listing.ID
    private let subjectForm: ListingSubjectForm
    private let now: @Sendable () -> Date
    private let log: Log
    /// The centre's offers on the listing, each the copy that has come furthest.
    private let held = Mutex<[ListingOffer.ID: ListingOffer]>([:])
    private let tasks = OwnedTasks<TaskKey>()

    /// Creates the policy and starts following the centre's offers on the listing.
    ///
    /// - Parameters:
    ///   - center: The centre that owns the offers, whose rules decide the answers.
    ///   - listingID: The listing the conversation is about.
    ///   - subjectForm: How a step's own subject names a listing, as the app's conversations name them; the listing's
    ///     identifier as it is by default.
    ///   - now: The date now, which decides which answers an offer still takes.
    ///   - log: Where to write what happens, under "listings-ui.offers".
    public init(
        center: ListingCenter,
        listingID: Listing.ID,
        subjectForm: ListingSubjectForm = .identifier,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "listings-ui.offers"
        self.center = center
        self.listingID = listingID
        self.subjectForm = subjectForm
        self.now = now
        self.log = log
        tasks.run(.follow, Task { [weak self, center] in
            for await snapshot in center.snapshots() {
                guard !Task.isCancelled else { return }
                self?.keep(snapshot.offers)
            }
        })
    }

    /// The answers `person` may give `offer` now under the listing's rules, as the conversation model's offer policy;
    /// none on an offer the centre doesn't hold as the conversation shows it.
    ///
    /// - Parameters:
    ///   - offer: The offer as the conversation's steps leave it.
    ///   - person: The person the card is shown to.
    public func answers(to offer: OfferProgress.Negotiation, by person: PersonID) -> [OfferSummary.Step] {
        guard let id = ListingOffer.ID(rawValue: offer.id.rawValue),
              let kept = held.withLock({ $0[id] }),
              kept.agrees(with: offer)
        else { return [] }
        return center.policy.negotiation.responses(to: kept, by: person, at: now()).map(\.step)
    }

    /// Takes the offer step `message` carries to the centre, as its author took it at the date they sent it, and keeps
    /// the offer it makes for the answers.
    ///
    /// A message with no step, a deleted one, the person's own not sent yet or failed, and one whose step is about
    /// another subject than the listing take nothing. The step is read on the listing the centre holds, so it reaches
    /// the centre while the backend can't be reached; the backend is read only for a listing the centre holds no copy
    /// of.
    ///
    /// - Parameter message: A message of the conversation.
    /// - Returns: The offer as the step leaves it; nil for a message that takes nothing.
    /// - Throws: ``NamusKitListings/ListingsError/notAllowed`` for a step dated further ahead of now than the centre's
    ///   rules' ``NamusKitListings/ListingOffer/Negotiation/clockTolerance``, what the step's mapping refuses (another
    ///   currency, an accept of another amount than the latest), the backend's error for a listing the centre holds no
    ///   copy of and can't read, and what the centre's ``NamusKitListings/ListingCenter/receive(_:from:at:)`` throws,
    ///   as for a step the rules refuse.
    @discardableResult
    public func receive(_ message: MessageRecord) async throws(ListingsError) -> ListingOffer? {
        guard !message.isDeleted, let record = message.body.offer, Self.hasReachedTheOtherSide(message) else {
            return nil
        }
        if let subject = record.subject, Listing.ID(subject, form: subjectForm) != listingID {
            log.debug("A step of the offer \(redacted: record.id) is about another subject: nothing taken")
            return nil
        }
        do throws(ListingsError) {
            let offer = try await take(record, by: message.key.author, at: message.sentDate)
            log.info("Took a step of the offer \(redacted: record.id) from the conversation")
            return offer
        } catch {
            log.warning("A step of the offer \(redacted: record.id) wasn't taken: \(error)")
            throw error
        }
    }

    // MARK: Helpers

    /// Takes `record`, by `author` at `date`, to the centre, and keeps the offer it makes. The step is read on the
    /// listing and offer the centre holds, as the centre works it out, so it reaches the centre while the backend
    /// can't be reached; only a listing the centre holds no copy of is read from the backend.
    private func take(
        _ record: MessageRecord.Offer,
        by author: PersonID,
        at date: Date
    ) async throws(ListingsError) -> ListingOffer {
        let tolerance = center.policy.negotiation.clockTolerance
        guard date <= now().addingTimeInterval(tolerance.timeInterval) else { throw .notAllowed }
        let snapshot = await center.snapshot
        let listing: Listing
        if let held = snapshot.listing(listingID) {
            listing = held
        } else {
            listing = try await center.listing(listingID)
        }
        let answered = snapshot.offers.first { $0.id.rawValue == record.id.rawValue }
        let step = try ListingOffer.Step(record, on: listing, answering: answered)
        let offer = try await center.receive(step, from: author, at: date)
        keep([offer])
        return offer
    }

    /// Keeps the offers on the listing among `offers`, each unless the copy held has come further.
    private func keep(_ offers: [ListingOffer]) {
        held.withLock { held in
            for offer in offers where offer.listingID == listingID {
                if let kept = held[offer.id], kept.hasComeFurther(than: offer) { continue }
                held[offer.id] = offer
            }
        }
    }

    /// Whether `message`'s step has reached the other side: someone else's has, and the person's own once it's sent.
    private static func hasReachedTheOtherSide(_ message: MessageRecord) -> Bool {
        guard message.direction == .outgoing, let status = message.status else { return true }
        return status != .pending && status != .failed
    }
}

extension ListingOfferPolicy {
    /// The policy's tasks.
    private enum TaskKey: Hashable, Sendable {
        /// Following the centre's offers.
        case follow
    }
}

extension ListingOffer {
    /// Whether this copy of the offer has come further than `other`: more rounds, or as many and ended.
    fileprivate func hasComeFurther(than other: ListingOffer) -> Bool {
        (rounds.count, progress) > (other.rounds.count, other.progress)
    }

    /// How far the offer's latest round has come, as last recorded: 0 while it waits for an answer, 1 once it ended.
    private var progress: Int {
        state == .made || state == .countered ? 0 : 1
    }

    /// Whether the offer stands as the conversation shows `offer`: the same currency and latest amount, named by the
    /// same person.
    fileprivate func agrees(with offer: OfferProgress.Negotiation) -> Bool {
        let bidder = latest.side == .buyer ? buyer : seller
        return currencyCode == offer.currencyCode && latest.amount == offer.amount && bidder == offer.bidder
    }
}

extension ListingOffer.Response.Kind {
    /// The answer as an offer's card offers it.
    fileprivate var step: OfferSummary.Step {
        switch self {
        case .counter: .counter
        case .accept: .accept
        case .decline: .decline
        case .withdraw: .withdraw
        }
    }
}
