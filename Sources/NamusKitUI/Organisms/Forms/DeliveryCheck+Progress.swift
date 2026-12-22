import SwiftUI

/// Where a delivery check is, from the checks its field runs and what a person does: the one owner of the view's own
/// state, so each rule is a step a test takes as the view does. Its field, a ``CheckedField``, owns what checking a
/// code takes: the rule's refusals, the spinner and a check that fails. The code an estimate is for is the app's to
/// say, in its ``DeliveryCheck/Answer``.
///
/// Pure value code: the view writes and announces what each step says, through ``DeliveryCheckLook``.
struct DeliveryCheckProgress: Equatable {
    /// Whether the app's check runs.
    private(set) var isChecking = false
    /// The code the person asked to change, by tapping Change while its answer showed: the field comes back over that
    /// code until a check ends or the field closes over another code's answer. Nil where they didn't, or the Change
    /// has ended since.
    private(set) var changing: String?
    /// How many checks have ended without throwing: each one's outcome is told, even the same as the last.
    private(set) var finishedChecks = 0

    /// The field started the app's check: the field stays while it runs.
    mutating func began() {
        isChecking = true
    }

    /// The app's check finished: the field closes over the app's answer, and the check counts, so its outcome is told.
    mutating func finished() {
        isChecking = false
        changing = nil
        finishedChecks += 1
    }

    /// The app's check stopped without finishing: it threw, which the field says, or the app cancelled it.
    mutating func stopped() {
        isChecking = false
    }

    /// The person asked to change `code`, whose answer shows: the field comes back over it.
    mutating func change(_ code: String) {
        changing = code
    }

    /// The field gave way to a code's answer, as when the app set a saved address's code with the answer it kept: the
    /// Change is over, so the code it was for shows its own kept answer when the app sets it again. A code with no
    /// answer never closes the field, so typing the changed code back in keeps it open.
    mutating func closed() {
        changing = nil
    }

    /// Whether the field shows for the `code` shown, trimmed, where the app's answer `isAnswered` it: with no answer
    /// for it, while a check runs, and while the person changes that code; else the code shows, with Change.
    func showsEntry(for code: String, isAnswered: Bool) -> Bool {
        !isAnswered || isChecking || changing == code
    }

    /// Whether the app's answer for the `code` shown, trimmed, shows under the check: unless the person is changing
    /// that code.
    func showsEstimate(for code: String) -> Bool {
        changing != code
    }
}
