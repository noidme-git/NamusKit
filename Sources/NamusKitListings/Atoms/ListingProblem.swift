import Foundation

/// Something wrong with a listing's content, and the field it's in, found by the category's schema or by the
/// backend.
///
/// The kit has no words for problems: the app words each kind for its field.
public struct ListingProblem: Sendable, Hashable, Codable {
    /// The field the problem is in.
    public var field: ListingField
    /// What's wrong.
    public var kind: Kind

    /// Creates a problem.
    ///
    /// - Parameters:
    ///   - field: The field it's in.
    ///   - kind: What's wrong.
    public init(_ field: ListingField, _ kind: Kind) {
        self.field = field
        self.kind = kind
    }

    /// What's wrong with a field.
    public enum Kind: Sendable, Hashable, Codable {
        /// It has no value, and needs one.
        case missing
        /// Its text has fewer characters than `minimum`, once trimmed.
        case tooShort(minimum: Int)
        /// Its text has more characters than `maximum`.
        case tooLong(maximum: Int)
        /// Its amount is below the lowest allowed.
        case belowMinimum(Decimal)
        /// Its amount is above the highest allowed.
        case aboveMaximum(Decimal)
        /// Its number isn't a whole number of steps of this size from the lowest allowed, or from zero.
        case notOnStep(Decimal)
        /// It names an option that isn't offered.
        case notAnOption
        /// It has fewer chosen than `minimum`.
        case tooFewChosen(minimum: Int)
        /// It has more chosen than `maximum`.
        case tooManyChosen(maximum: Int)
        /// Its day is earlier than allowed.
        case tooEarly
        /// Its day is later than allowed.
        case tooLate
        /// Its value is of another kind than the field takes.
        case wrongKind
        /// It has a value, or a part of one, that the category doesn't take.
        case notApplicable
        /// It has changed, and can't once the listing has been live.
        case fixed
        /// The backend refused it, with its code and its message; never logged.
        case rejected(code: String, message: String?)
    }
}
