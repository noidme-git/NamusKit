import NamusKitCore

/// What went wrong with a listing, an offer, a search or a request to the marketplace's backend.
///
/// The cases say what happened, whatever backend the app uses: an adapter maps its own failures onto them and logs
/// its own transport's details. ``isRetryable`` says whether trying again later might help.
public enum ListingsError: Error, Sendable, Hashable, Codable {
    /// What was asked for doesn't exist, or no longer does.
    case notFound
    /// The person may not do this, or not now: someone else's listing, a move its state doesn't allow.
    case notAllowed
    /// The content has these problems, found by the schema or by the backend.
    case invalid([ListingProblem])
    /// The amount isn't one the step allows: zero or less, in another currency, or the same as the last one.
    case invalidAmount
    /// The person has no allowance left for this purpose.
    case allowanceNeeded(Allowance.Purpose)
    /// The backend needs the person to verify who they are first.
    case verificationNeeded
    /// It changed on the backend since the person last saw it.
    case conflict
    /// It's already there, such as a saved search with the same query.
    case duplicate
    /// A limit is reached, such as the open offers one buyer may make.
    case limitReached
    /// Its time ran out, such as an offer not answered in time.
    case expired
    /// The backend asks to wait before trying again, for `retryAfter` when it says.
    case rateLimited(retryAfter: Duration?)
    /// The device couldn't reach the backend.
    case networkUnavailable
    /// The backend couldn't do it now.
    case serverUnavailable
    /// The backend needs the person to sign in again.
    case unauthorized
    /// The backend doesn't do this, so the part of the marketplace that needs it stays empty.
    case unsupported
    /// What came back couldn't be read, or broke the kit's limits.
    case malformed
    /// Something went wrong that the backend's adapter doesn't recognise.
    case unexpected

    /// Whether trying again later might succeed: when the backend asked to wait, couldn't be reached or couldn't do
    /// it now, or the person needs to sign in again.
    public var isRetryable: Bool {
        switch self {
        case .rateLimited, .networkUnavailable, .serverUnavailable, .unauthorized: true
        default: false
        }
    }
}

extension ListingsError: LoggableError {
    /// The case and only what's safe to read: how many problems, the kind of an allowance's purpose, and how long
    /// to wait, such as `ListingsError.invalid(count: 2)`. Never a problem's code or message, nor a purpose's words.
    public var logDescription: String {
        switch self {
        case .invalid(let problems): "ListingsError.invalid(count: \(problems.count))"
        case .allowanceNeeded(.listings): "ListingsError.allowanceNeeded(listings)"
        case .allowanceNeeded(.placement): "ListingsError.allowanceNeeded(placement)"
        case .allowanceNeeded(.other): "ListingsError.allowanceNeeded(other)"
        case .rateLimited(let retryAfter?): "ListingsError.rateLimited(retryAfter: \(retryAfter))"
        case .rateLimited(nil): "ListingsError.rateLimited"
        case .notFound: "ListingsError.notFound"
        case .notAllowed: "ListingsError.notAllowed"
        case .invalidAmount: "ListingsError.invalidAmount"
        case .verificationNeeded: "ListingsError.verificationNeeded"
        case .conflict: "ListingsError.conflict"
        case .duplicate: "ListingsError.duplicate"
        case .limitReached: "ListingsError.limitReached"
        case .expired: "ListingsError.expired"
        case .networkUnavailable: "ListingsError.networkUnavailable"
        case .serverUnavailable: "ListingsError.serverUnavailable"
        case .unauthorized: "ListingsError.unauthorized"
        case .unsupported: "ListingsError.unsupported"
        case .malformed: "ListingsError.malformed"
        case .unexpected: "ListingsError.unexpected"
        }
    }
}
