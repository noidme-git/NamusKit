import SwiftUI

extension ScrollViewProxy {
    /// Scrolls the least way that shows the view `id` whole, at once, with no motion of its own, even inside a change
    /// the app animates: keeping a choice in view asks for no scrolling motion. The kit's one rule for it, which its
    /// lines of choices, its tab strips and its rails keep their chosen one in view by.
    @MainActor
    func scrollAtOnce(to id: some Hashable) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            scrollTo(id)
        }
    }
}
