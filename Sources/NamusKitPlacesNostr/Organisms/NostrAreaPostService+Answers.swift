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

    /// What a failure to make, sign or send a write means: a signer, store or task that can't go on now is unavailable,
    /// a signer that says no is unauthorized, and an answer that can't be trusted is malformed.
    static func error(ofFailure error: any Error) -> AreaPostError {
        switch error {
        case let error as AreaPostError: error
        case SignerError.refused: .unauthorized
        case SignerError.invalidAnswer, SignerError.malformed, is NostrError: .malformed
        default: .unavailable
        }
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

    /// The relays that answered for good: those that took the event, or refused it in a way sending it again won't
    /// change.
    static func answered(_ outcomes: [URL: PublishOutcome], held: RelayReason.Pattern?) -> Set<URL> {
        Set(outcomes.filter { _, outcome in
            switch outcome {
            case .accepted: true
            case .refused(let reason): [.done, .held, .refused].contains(reason.meaning(held: held))
            case .failed, .timedOut: false
            }
        }.keys)
    }

    /// The post `draft` became as the event `id` the transport kept from an earlier run, which no relay serves now,
    /// dated as its event was made again now; nil when its author is no one the app knows.
    static func post(
        _ draft: AreaPost<Body>.Draft,
        id: Event.ID,
        unsigned: UnsignedEvent,
        author people: PersonKeys
    ) -> AreaPost<Body>? {
        guard let author = people.person(for: unsigned.author),
              let postID = AreaPost<Body>.ID(rawValue: id.hexEncodedString()) else { return nil }
        return AreaPost(
            id: postID,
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
