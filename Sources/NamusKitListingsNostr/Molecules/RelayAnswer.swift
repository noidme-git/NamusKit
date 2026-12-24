import Foundation
import NamusKitListings
import NamusKitNostr

/// What the app's relay's answer to a published event means for the change that sent it: done, held for review, or
/// the ``ListingsError`` it throws, which says whether sending the same event again later might help.
///
/// | The relay's answer | The change |
/// |---|---|
/// | OK, or `duplicate:` either way | done: the relay holds the event |
/// | a reason that starts with the held prefix | held: the relay holds the listing for review |
/// | `rate-limited:` | ``ListingsError/rateLimited(retryAfter:)``, sent again later |
/// | `auth-required:` | ``ListingsError/unauthorized``, sent again once the relay has credentials |
/// | `error:`, or no answer in time | ``ListingsError/serverUnavailable``, sent again later |
/// | the connection failed | ``ListingsError/networkUnavailable``, sent again later |
/// | `restricted:`, `blocked:`, `invalid:`, `pow:` or another refusal | ``ListingsError/notAllowed``, not sent again |
/// | none, as the event wasn't sent: the relay would refuse it | ``ListingsError/notAllowed``, not sent again |
/// | none, as the pool deferred it for the relay's health | ``ListingsError/serverUnavailable``, sent again later |
enum RelayAnswer: Equatable {
    /// The relay holds the event.
    case done
    /// The relay holds the listing for review: it isn't shown yet.
    case held

    /// The meaning of the answer of the relay at `url` to `publication`, as ``init(_:heldPrefix:)`` reads it: or
    /// ``ListingsError/serverUnavailable`` when the pool deferred the event at that relay for its health, so the change
    /// is sent again later, once the relay may take it.
    ///
    /// - Parameter heldPrefix: How the relay starts a reason that holds a listing for review, matched without regard
    ///   to case; empty for a relay that holds none.
    init(_ publication: Publication, from url: URL, heldPrefix: String) throws(ListingsError) {
        if publication.deferred.contains(url) {
            throw .serverUnavailable
        }
        try self.init(publication.outcomes[url], heldPrefix: heldPrefix)
    }

    /// The meaning of `outcome`, a relay's answer; nil when the event wasn't sent to the relay, because it would refuse
    /// it, as its published limits say, or the pool has no relay at its URL. Either way sending the same event again
    /// changes nothing, as for a relay's own refusal.
    ///
    /// - Parameter heldPrefix: How the relay starts a reason that holds a listing for review, matched without regard
    ///   to case; empty for a relay that holds none.
    init(_ outcome: PublishOutcome?, heldPrefix: String) throws(ListingsError) {
        switch outcome {
        case .accepted(let reason):
            self = Self.isHeld(reason, prefix: heldPrefix) ? .held : .done
        case .refused(let reason):
            self = try Self.isHeld(reason, prefix: heldPrefix) ? .held : Self.refusal(reason)
        case .failed:
            throw .networkUnavailable
        case .timedOut:
            throw .serverUnavailable
        case nil:
            throw .notAllowed
        }
    }

    /// What a refusal that doesn't hold the listing means: done for a `duplicate:`, else the error its code says.
    private static func refusal(_ reason: RelayReason) throws(ListingsError) -> RelayAnswer {
        switch reason.code {
        case .duplicate: .done
        case .rateLimited: throw .rateLimited(retryAfter: nil)
        case .credentialRequired: throw .unauthorized
        case .error: throw .serverUnavailable
        case .restricted, .blocked, .proofOfWork, .invalid, .muted, .unsupported, .replaced, .deleted, nil:
            throw .notAllowed
        }
    }

    private static func isHeld(_ reason: RelayReason, prefix: String) -> Bool {
        !prefix.isEmpty && reason.message.lowercased().hasPrefix(prefix.lowercased())
    }
}

/// A relay's answer as the service reads it from a relay other than the app's, whose answers never decide a change.
extension PublishOutcome {
    /// Whether the relay may hold the event: it took it, said it had it already, or didn't answer in time.
    var mayHoldEvent: Bool {
        switch self {
        case .accepted, .timedOut: true
        case .refused(let reason): reason.code == .duplicate
        case .failed: false
        }
    }

    /// Whether sending the event to the relay again might bring another answer, as ``RelayAnswer`` reads one: after a
    /// rate limit, a want of credentials, the relay's failure, no answer in time or a failed connection. Never once
    /// the relay holds the event, nor after a refusal that won't pass however often it's sent.
    var isWorthSendingAgain: Bool {
        do throws(ListingsError) {
            _ = try RelayAnswer(self, heldPrefix: "")
            return false
        } catch {
            return error.isRetryable
        }
    }
}
