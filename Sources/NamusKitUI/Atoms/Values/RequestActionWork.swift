import Foundation

/// One action on a request at a time, as a request's bar and its row ask the app to perform them: the action the app
/// works on, and whether the last one failed. A tap while the app works on one is ignored, so a double tap, or a tap
/// on another of the request's actions, never asks the app twice.
struct RequestActionWork: Hashable {
    /// The action the app works on; nil while it works on none.
    private(set) var working: RequestAction?
    /// Whether the last action failed: until another starts, or the request moves on.
    private(set) var hasFailed = false

    /// Whether the app works on an action.
    var isWorking: Bool {
        working != nil
    }

    /// Starts `action` where the app works on none, and whether it did: while it works on one, nothing changes.
    mutating func start(_ action: RequestAction) -> Bool {
        guard working == nil else { return false }
        working = action
        hasFailed = false
        return true
    }

    /// The action under way ended: it went through, or it failed.
    mutating func end(went: Bool) {
        working = nil
        hasFailed = !went
    }

    /// The request moved on, as the app says: a failure no longer stands.
    mutating func requestMoved() {
        hasFailed = false
    }
}
