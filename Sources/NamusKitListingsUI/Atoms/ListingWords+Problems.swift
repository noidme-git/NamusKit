import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

// The kit's own words for what's wrong with a listing: each problem with a field, and the reasons to report one.
extension ListingWords.Standard {
    // swiftlint:disable cyclomatic_complexity function_body_length - one message for each kind of problem
    /// What each problem says, with its number where it has one.
    @usableFromInline
    static func problem(_ problem: ListingProblem) -> LocalizedStringResource {
        switch problem.kind {
        case .missing:
            LocalizedStringResource(
                "Required", bundle: #bundle,
                comment: "Under a listing form's field that needs a value and has none."
            )
        case .tooShort(let minimum):
            LocalizedStringResource(
                "Use at least \(minimum) characters", bundle: #bundle,
                comment: "Under a listing form's text field that's too short: the fewest characters it takes."
            )
        case .tooLong(let maximum):
            LocalizedStringResource(
                "Use at most \(maximum) characters", bundle: #bundle,
                comment: "Under a listing form's text field that's too long: the most characters it takes."
            )
        case .belowMinimum(let minimum):
            LocalizedStringResource(
                "Enter \(minimum, format: .number) or more", bundle: #bundle,
                comment: "Under a listing form's number field below its lowest: the lowest number it takes."
            )
        case .aboveMaximum(let maximum):
            LocalizedStringResource(
                "Enter \(maximum, format: .number) or less", bundle: #bundle,
                comment: "Under a listing form's number field above its highest: the highest number it takes."
            )
        case .notOnStep(let step):
            LocalizedStringResource(
                "Use steps of \(step, format: .number)", bundle: #bundle,
                comment: "Under a listing form's number field that takes only whole steps of this size."
            )
        case .notAnOption:
            LocalizedStringResource(
                "Choose one of the options", bundle: #bundle,
                comment: "Under a listing form's choice holding something it doesn't offer."
            )
        case .tooFewChosen(let minimum):
            LocalizedStringResource(
                "Choose at least \(minimum)", bundle: #bundle,
                comment: "Under a listing form's choice of several with too few chosen: the fewest it takes."
            )
        case .tooManyChosen(let maximum):
            LocalizedStringResource(
                "Choose at most \(maximum)", bundle: #bundle,
                comment: "Under a listing form's choice of several with too many chosen: the most it takes."
            )
        case .tooEarly:
            LocalizedStringResource(
                "Choose a later date", bundle: #bundle,
                comment: "Under a listing form's date field whose date is earlier than allowed."
            )
        case .tooLate:
            LocalizedStringResource(
                "Choose an earlier date", bundle: #bundle,
                comment: "Under a listing form's date field whose date is later than allowed."
            )
        case .wrongKind:
            LocalizedStringResource(
                "This doesn't fit here", bundle: #bundle,
                comment: "Under a listing form's field holding a value of another kind than it takes."
            )
        case .notApplicable:
            LocalizedStringResource(
                "This doesn't apply to this category", bundle: #bundle,
                comment: "Under a listing form's field the listing's category doesn't take."
            )
        case .fixed:
            LocalizedStringResource(
                "This can't change once the listing has been live", bundle: #bundle,
                comment: "Under a listing form's field that can't be changed after the listing was shown."
            )
        case .rejected:
            LocalizedStringResource(
                "This wasn't accepted", bundle: #bundle,
                comment: "Under a listing form's field the marketplace refused, where it gave no reason."
            )
        }
    }
    // swiftlint:enable cyclomatic_complexity function_body_length

    /// The reasons a listing may be reported for; "Something else" asks for details.
    @usableFromInline
    static let reportReasons = [
        ReportForm.Reason(
            id: "scam",
            title: Text(LocalizedStringResource(
                "Scam or fraud", bundle: #bundle, comment: "A reason to report a listing: it's a scam."
            ))
        ),
        ReportForm.Reason(
            id: "prohibited",
            title: Text(LocalizedStringResource(
                "Not allowed on the marketplace", bundle: #bundle,
                comment: "A reason to report a listing: what it offers isn't allowed."
            ))
        ),
        ReportForm.Reason(
            id: "offensive",
            title: Text(LocalizedStringResource(
                "Offensive or inappropriate", bundle: #bundle,
                comment: "A reason to report a listing: its words or photos are offensive."
            ))
        ),
        ReportForm.Reason(
            id: "wrong-category",
            title: Text(LocalizedStringResource(
                "Wrong category", bundle: #bundle,
                comment: "A reason to report a listing: it's posted in the wrong category."
            ))
        ),
        ReportForm.Reason(
            id: "unavailable",
            title: Text(LocalizedStringResource(
                "No longer available", bundle: #bundle,
                comment: "A reason to report a listing: what it offers has gone, but it's still shown."
            ))
        ),
        ReportForm.Reason(
            id: "other",
            title: Text(LocalizedStringResource(
                "Something else", bundle: #bundle,
                comment: "A reason to report a listing, after which the person writes what's wrong."
            )),
            requiresDetails: true
        )
    ]
}
