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
enum RelayAnswer: Equatable {
    /// The relay holds the event.
    case done
    /// The relay holds the listing for review: it isn't shown yet.
    case held

    /// The meaning of `outcome`, a relay's answer; nil when the pool has no relay at the URL it was sent to.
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
            throw .unexpected
        }
    }

    /// What a refusal that doesn't hold the listing means: done for a `duplicate:`, else the error its code says.
    private static func refusal(_ reason: RelayReason) throws(ListingsError) -> RelayAnswer {
        switch reason.code {
        case .duplicate: .done
        case .rateLimited: throw .rateLimited(retryAfter: nil)
        case .credentialRequired: throw .unauthorized
        case .error: throw .serverUnavailable
        case .restricted, .blocked, .proofOfWork, .invalid, .muted, .unsupported, nil: throw .notAllowed
        }
    }

    private static func isHeld(_ reason: RelayReason, prefix: String) -> Bool {
        !prefix.isEmpty && reason.message.lowercased().hasPrefix(prefix.lowercased())
    }
}
