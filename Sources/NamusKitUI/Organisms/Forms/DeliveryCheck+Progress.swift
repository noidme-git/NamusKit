import SwiftUI

/// Where a delivery check is, from the checks its field runs and what a person does: the one owner of the view's own
/// state, so each rule is a step a test takes as the view does. Its field, a ``CheckedField``, owns what checking a
/// code takes: the rule's refusals, the spinner and a check that fails.
///
/// Pure value code: the view writes and announces what each step says, through ``DeliveryCheckLook``.
struct DeliveryCheckProgress: Equatable {
    /// The code the app is checking; nil while no check runs.
    private(set) var checking: String?
    /// Whether the person asked to change the code checked, which brings the field back.
    private(set) var isEditing = false
    /// How many checks have ended without throwing: each one's outcome is told, even the same as the last.
    private(set) var finishedChecks = 0
    /// The code the app's estimate answers: the code of the last check that ended, or the code shown as the app's
    /// estimate last showed or changed without a check; nil before either.
    private(set) var answered: String?

    /// The field started the app's check of `code`: the field stays while it runs.
    mutating func began(_ code: String) {
        checking = code
    }

    /// The app's check of `code` finished: it answers `code`, closes the field and counts, so its outcome is told.
    mutating func finished(_ code: String) {
        checking = nil
        isEditing = false
        answered = code
        finishedChecks += 1
    }

    /// The app's check stopped without finishing: it threw, which the field says, or it was cancelled, as the view
    /// went away.
    mutating func stopped() {
        checking = nil
    }

    /// The person asked to change the code checked: the field comes back.
    mutating func change() {
        isEditing = true
    }

    /// The app's estimate showed, or changed, while no check ran, as one the app kept for a saved address: it answers
    /// `code`, the code shown with it. One that shows while a check runs answers that check's code, as it ends.
    mutating func estimateShown(for code: String) {
        guard checking == nil else { return }
        answered = code
    }

    /// Whether the field shows, for the app's `code`, trimmed, where it `hasEstimate`: with no estimate, while the
    /// person changes the code or a check runs, and where the code is no longer the one the estimate answers, as when
    /// the app sets another; else the code checked shows, with Change.
    func showsEntry(hasEstimate: Bool, code: String) -> Bool {
        !hasEstimate || isEditing || checking != nil || isStale(code: code)
    }

    /// Whether the app's estimate shows under the check, for its `code`, trimmed: unless the person is changing the
    /// code, or the estimate answers another code.
    func showsEstimate(code: String) -> Bool {
        !isEditing && !isStale(code: code)
    }

    /// Whether the estimate answers a code other than `code`: never where the code it answers isn't known.
    private func isStale(code: String) -> Bool {
        answered.map { $0 != code } ?? false
    }
}
