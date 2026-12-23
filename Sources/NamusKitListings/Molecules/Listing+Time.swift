import Foundation

extension Listing {
    /// Where the listing is at `date`, with time's move applied: once its expiration date has come, a listing in a
    /// state the lifecycle lets expire is in the state the expire move leads to (the first in ``Listing/State``'s
    /// order, if it leads to several), and in any other state it stays as it is.
    ///
    /// The backend's state is the listing's ``state``; this is what it is now, before the backend says so.
    ///
    /// - Parameters:
    ///   - date: The moment asked about.
    ///   - lifecycle: The marketplace's lifecycle; the standard one by default.
    public func state(at date: Date, lifecycle: ListingLifecycle = .standard) -> State {
        guard let expirationDate, expirationDate <= date else { return state }
        let expired = lifecycle.states(after: .expire, from: state)
        return State.allCases.first(where: expired.contains) ?? state
    }
}
