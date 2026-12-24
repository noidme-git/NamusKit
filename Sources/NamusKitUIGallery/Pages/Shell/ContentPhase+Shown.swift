import Foundation
import NamusKitUI

/// The one rule every page value follows for what its template shows of a load.
extension ContentPhase {
    /// What a page shows for a load in this phase that holds `isEmpty` of what the page lists: its empty state where a
    /// load that finished, or one kept from before the app went offline, holds nothing; otherwise this phase.
    func shown(isEmpty: Bool) -> ContentPhase {
        switch self {
        case .loaded, .offline: isEmpty ? .empty : self
        case .loading, .empty, .failed: self
        }
    }
}
