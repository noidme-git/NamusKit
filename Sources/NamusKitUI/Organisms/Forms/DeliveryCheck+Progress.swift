import SwiftUI

/// Where a delivery check is, from what a person does and the checks that end: the one owner of the view's state, so
/// each rule is a step a test takes as the view does.
///
/// Pure value code: the view writes, announces and plays what each step says, through ``DeliveryCheckLook``.
struct DeliveryCheckProgress: Equatable {
    /// The code the app is checking; nil while no check runs.
    private(set) var checking: String?
    /// Whether the last code tapped was refused by the app's rule.
    private(set) var isInvalid = false
    /// Whether the last check threw.
    private(set) var didFail = false
    /// Whether the person asked to change the code checked, which brings the field back.
    private(set) var isEditing = false
    /// How many checks have ended without throwing: each one's outcome is told, even the same as the last.
    private(set) var finishedChecks = 0
    /// How many codes the app's rule refused: each plays the theme's warning haptic.
    private(set) var refusals = 0
    /// The code the app's estimate answers: the code of the last check that ended, or the code shown when an estimate
    /// first showed without a check; nil before either.
    private(set) var answered: String?

    /// Takes what a tap on Check started, ``DeliveryCheckLook/tapCheck(code:isValid:events:locale:announcer:)``: a
    /// refused code is marked and counted, a check runs, and nothing typed changes nothing. Either clears the last
    /// error.
    mutating func begin(_ start: DeliveryCheckLook.Start) {
        switch start {
        case .nothing:
            return
        case .invalid:
            isInvalid = true
            didFail = false
            refusals += 1
        case .checking(let code):
            isInvalid = false
            didFail = false
            checking = code
        }
    }

    /// Ends the check of `code` as `outcome` says: one that finished answers `code`, closes the field and counts, so
    /// its outcome is told; one that threw says so under the field; one cancelled, as the view went away, changes
    /// nothing.
    mutating func end(_ outcome: DeliveryCheckLook.Outcome, of code: String) {
        switch outcome {
        case .cancelled:
            return
        case .failed:
            didFail = true
        case .finished:
            didFail = false
            isEditing = false
            answered = code
            finishedChecks += 1
        }
        checking = nil
    }

    /// The person asked to change the code checked: the field comes back.
    mutating func change() {
        isEditing = true
    }

    /// The person typed in the field: the last error goes.
    mutating func typed() {
        isInvalid = false
        didFail = false
    }

    /// The app's estimate showed while no check ran, as one the app keeps from before: it answers `code`, the code
    /// shown with it. One that shows while a check runs answers that check's code, as it ends.
    mutating func estimateShown(for code: String) {
        guard checking == nil else { return }
        answered = code
    }

    /// Whether the field and Check show, for the app's `code`, trimmed, where it `hasEstimate`: with no estimate, while
    /// the person changes the code or a check runs, and where the code is no longer the one the estimate answers, as
    /// when the app sets another; else the code checked shows, with Change.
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
