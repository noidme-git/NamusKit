import NamusKitListings
import NamusKitUI

extension ValidationMessage.Reason {
    /// The kind of message a field shows for a listing's problem, so a field reads and marks it as NamusKitUI's
    /// fields do every reason.
    ///
    /// - ``ValidationMessage/Reason/missing``: missing, or too few chosen.
    /// - ``ValidationMessage/Reason/tooShort``: too short.
    /// - ``ValidationMessage/Reason/tooLong``: too long, or too many chosen.
    /// - ``ValidationMessage/Reason/format``: below the minimum, above the maximum, off the step, too early, too late,
    ///   the wrong kind, or not an option.
    /// - ``ValidationMessage/Reason/other``: not asked, fixed once live, or refused by the backend.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameter kind: What's wrong.
    public init(_ kind: ListingProblem.Kind) {
        self = switch kind {
        case .missing, .tooFewChosen: .missing
        case .tooShort: .tooShort
        case .tooLong, .tooManyChosen: .tooLong
        case .belowMinimum, .aboveMaximum, .notOnStep, .tooEarly, .tooLate, .wrongKind, .notAnOption: .format
        case .notApplicable, .fixed, .rejected: .other
        }
    }
}
