import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces

// MARK: What answers mean

extension NostrAreaPostService {
    /// What `result` means for a write: nil when the relays have it, posted or held.
    static func error(of result: PublishResult, held: RelayReason.Pattern?) -> AreaPostError? {
        switch result.verdict {
        case .accepted, .held:
            return nil
        case .retry(let after?):
            return .rateLimited(retryAfter: after)
        case .retry(nil):
            let isRateLimited = result.outcomes.values.contains { outcome in
                if case .refused(let reason) = outcome { reason.meaning(held: held) == .retrySoon } else { false }
            }
            return isRateLimited ? .rateLimited(retryAfter: nil) : .unavailable
        case .refused(let reason):
            return error(refusal: reason, held: held)
        case .refusedLocally(.tooLarge):
            return .tooLarge
        case .refusedLocally(.expired):
            return .invalid(field: AreaTags.expiration)
        case .remake:
            return .refused
        }
    }

    /// What a refusal for good means, through its rule: a quota is a limit reached, and a rule that names a field, or
    /// an `invalid:` answer, is invalid.
    static func error(refusal reason: RelayReason, held: RelayReason.Pattern?) -> AreaPostError {
        if reason.ruleRef?.isLimitReached == true {
            return .limitReached
        }
        if reason.meaning(held: held) == .needsLogin {
            return .unauthorized
        }
        if let field = reason.ruleRef?.field {
            return .invalid(field: field)
        }
        return reason.code == .invalid ? .invalid(field: nil) : .refused
    }

    /// The relays that may hold the event now: those that took it, held it, or didn't answer in time.
    static func holders(of outcomes: [URL: PublishOutcome], held: RelayReason.Pattern?) -> Set<URL> {
        Set(outcomes.filter { _, outcome in
            switch outcome {
            case .accepted, .timedOut: true
            case .refused(let reason): reason.meaning(held: held) == .held
            case .failed: false
            }
        }.keys)
    }

    /// The relays that answered for good: those that took the event or had it, held it, or refused it in a way sending
    /// it again won't change.
    static func answered(_ outcomes: [URL: PublishOutcome], held: RelayReason.Pattern?) -> Set<URL> {
        Set(outcomes.filter { _, outcome in !mayTakeLater(outcome, held: held) }.keys)
    }

    /// Whether a relay that answered `outcome` may take the event when it's sent again, as the app's relay's answer
    /// is read: after a failure, no answer in time, a rate limit, the relay's own error or a want of credentials. One
    /// that took it or had it, held it, or refused it otherwise, as for want of proof of work, won't, however often the
    /// same event is sent.
    static func mayTakeLater(_ outcome: PublishOutcome, held: RelayReason.Pattern?) -> Bool {
        switch outcome {
        case .accepted: false
        case .failed, .timedOut: true
        case .refused(let reason): [.retrySoon, .retryLater, .needsLogin].contains(reason.meaning(held: held))
        }
    }

    /// Those of `relays` that may take the deletion `result` answers when it's sent again: each the relay service
    /// deferred it at for the relay's health, with the wait until it takes writes again, and each whose answer, read
    /// as ``mayTakeLater(_:held:)`` reads it, says so, with the wait a rate-limited one asks for.
    static func pending(
        of relays: Set<URL>,
        in result: PublishResult,
        held: RelayReason.Pattern?
    ) -> PendingRelays {
        var pending = PendingRelays()
        for url in relays {
            if let wait = result.deferred[url] {
                pending.relays.insert(url)
                pending.waits.append(wait)
            } else if let outcome = result.outcomes[url], mayTakeLater(outcome, held: held) {
                pending.relays.insert(url)
                if case .refused(let reason) = outcome, reason.meaning(held: held) == .retrySoon {
                    pending.waits.append(reason.retryAfter)
                }
            }
        }
        return pending
    }

    /// The relays a withdrawal's deletions may still reach when they're sent again, and the waits they ask for.
    struct PendingRelays {
        /// The relays that may take a deletion when it's sent again.
        var relays: Set<URL> = []
        /// The wait of each that asks to wait rather than failed: one deferred for its health, and one rate-limited,
        /// nil when it gave no wait.
        var waits: [Duration?] = []

        /// What the withdrawal throws while a relay is pending: ``AreaPostError/rateLimited(retryAfter:)``, for the
        /// longest wait given, when one asks to wait, else ``AreaPostError/unavailable``; nil when none is pending.
        var error: AreaPostError? {
            if relays.isEmpty {
                return nil
            }
            return waits.isEmpty ? .unavailable : .rateLimited(retryAfter: waits.compactMap(\.self).max())
        }

        /// Adds the relays another deletion of the withdrawal may still reach.
        mutating func formUnion(_ other: Self) {
            relays.formUnion(other.relays)
            waits += other.waits
        }
    }

    /// The post `draft` became as the event `id`, by `author`, when its event can't be read back: one the transport
    /// kept from an earlier run that no relay serves now, or one the feed's codec doesn't read. It's dated when this
    /// write began.
    static func post(
        _ draft: AreaPost<Body>.Draft,
        id: Event.ID,
        unsigned: UnsignedEvent,
        author: PersonID
    ) -> AreaPost<Body> {
        AreaPost(
            id: AreaPost<Body>.ID(id),
            author: author,
            address: unsigned.address.flatMap { AreaPost<Body>.Address(rawValue: $0.tagValue) },
            scope: draft.scope,
            topics: draft.topics,
            labels: draft.labels,
            creationDate: unsigned.createdAt,
            expirationDate: draft.expirationDate,
            body: draft.body
        )
    }
}

extension AreaPost.ID {
    /// The ID of the post an event is: the event's ID as 64 hex digits, which a post's ID always takes.
    init(_ id: Event.ID) {
        guard let postID = Self(rawValue: id.hexEncodedString()) else {
            preconditionFailure("A post's ID takes 1 to 128 bytes, so an event ID's 64 hex digits.")
        }
        self = postID
    }
}
