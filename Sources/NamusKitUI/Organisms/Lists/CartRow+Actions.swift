import SwiftUI

/// What the app's own actions on a line in the cart do, such as buying it now: each is a button of its own after the
/// row's, drawn and read by ``MenuActionButtons``, which the row writes by its place before it runs.
extension CartRowLook {
    /// Runs the app's action `id` among `actions` on the line `lineID`, written to `events` first by its place, the
    /// line's identifier redacted; nothing where the actions no longer hold it, so actions that changed never run one
    /// in place of another.
    @MainActor
    static func runAction(_ id: MenuAction.ID, in actions: [MenuAction], lineID: String, events: CartRowEvents) {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        events.actionTapped(index: index, id: lineID)
        actions[index].perform()
    }
}
