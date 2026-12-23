import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

extension ListingWords {
    /// The kit's own words, each from its catalogue, with a comment for its translators.
    @usableFromInline
    enum Standard {
        /// What a listing's state is called; a closed listing whose deal went through is "Sold".
        @usableFromInline
        static func state(_ state: Listing.State, _ outcome: Listing.Closing.Outcome?) -> LocalizedStringResource {
            switch (state, outcome) {
            case (.draft, _):
                LocalizedStringResource("Draft", bundle: #bundle, comment: "A listing's state: written, never sent.")
            case (.inReview, _):
                LocalizedStringResource(
                    "Under review", bundle: #bundle,
                    comment: "A listing's state: sent, and waiting for the marketplace to approve it."
                )
            case (.live, _):
                LocalizedStringResource(
                    "Active", bundle: #bundle, comment: "A listing's state: shown to everyone."
                )
            case (.paused, _):
                LocalizedStringResource(
                    "Paused", bundle: #bundle,
                    comment: "A listing's state: taken out of the results by its owner for a while."
                )
            case (.closed, .completed?):
                LocalizedStringResource(
                    "Sold", bundle: #bundle,
                    comment: "A listing's state: ended by its owner because the deal went through: sold, let or filled."
                )
            case (.closed, _):
                LocalizedStringResource(
                    "Closed", bundle: #bundle, comment: "A listing's state: ended by its owner without a deal."
                )
            case (.expired, _):
                LocalizedStringResource(
                    "Expired", bundle: #bundle,
                    comment: "A listing's state: out of the results because its time ran out."
                )
            case (.rejected, _):
                LocalizedStringResource(
                    "Rejected", bundle: #bundle,
                    comment: "A listing's state: turned down by the marketplace before it went live."
                )
            case (.removed, _):
                LocalizedStringResource(
                    "Removed", bundle: #bundle,
                    comment: "A listing's state: taken down by the marketplace after it went live."
                )
            }
        }

        /// What the button of each of the owner's moves says, in title case; nil for the moderators' and time's.
        @usableFromInline
        static func move(_ move: Listing.Move) -> LocalizedStringResource? {
            switch move {
            case .submit:
                LocalizedStringResource(
                    "Publish", bundle: #bundle,
                    comment: "A button: sends the person's listing to be published. Title case."
                )
            case .edit:
                LocalizedStringResource(
                    "Edit", bundle: #bundle, comment: "A button: changes what the person's listing says. Title case."
                )
            case .pause:
                LocalizedStringResource(
                    "Pause", bundle: #bundle,
                    comment: "A button: takes the person's listing out of the results for a while. Title case."
                )
            case .resume:
                LocalizedStringResource(
                    "Resume", bundle: #bundle,
                    comment: "A button: puts the person's paused listing back in the results. Title case."
                )
            case .close:
                LocalizedStringResource(
                    "Mark as Sold", bundle: #bundle,
                    comment: "A button: ends the person's listing because the deal went through. Title case."
                )
            case .renew:
                LocalizedStringResource(
                    "Renew", bundle: #bundle,
                    comment: "A button: puts the person's expired listing back for another term. Title case."
                )
            case .appeal:
                LocalizedStringResource(
                    "Appeal", bundle: #bundle,
                    comment: "A button: asks the marketplace to look again at its decision on a listing. Title case."
                )
            case .approve, .reject, .remove, .reinstate, .expire:
                nil
            }
        }

        /// What each field a listing always has is called; an attribute the catalogue held lacks is "Details".
        @usableFromInline
        static func fieldName(_ field: ListingField) -> LocalizedStringResource {
            switch field {
            case .category:
                LocalizedStringResource(
                    "Category", bundle: #bundle, comment: "A listing form's field: the category the listing is in."
                )
            case .title:
                LocalizedStringResource("Title", bundle: #bundle, comment: "A listing form's field: its title.")
            case .details:
                LocalizedStringResource(
                    "Description", bundle: #bundle,
                    comment: "A listing form's field: what the owner writes about the thing, in their words."
                )
            case .price:
                LocalizedStringResource("Price", bundle: #bundle, comment: "A listing form's field: its price.")
            case .photos:
                LocalizedStringResource("Photos", bundle: #bundle, comment: "A listing form's field: its photos.")
            case .locality:
                LocalizedStringResource(
                    "Location", bundle: #bundle, comment: "A listing form's field: where the thing is."
                )
            case .attribute:
                LocalizedStringResource(
                    "Details", bundle: #bundle,
                    comment: "A listing form's field whose own name isn't known: one of the category's details."
                )
            }
        }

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

        /// How often a saved search alerts.
        @usableFromInline
        static func alerts(_ alerts: SavedSearch.Alerts) -> LocalizedStringResource {
            switch alerts {
            case .off:
                LocalizedStringResource(
                    "Off", bundle: #bundle, comment: "A saved search's alerts setting: no alerts of new listings."
                )
            case .asTheyCome:
                LocalizedStringResource(
                    "As they come", bundle: #bundle,
                    comment: "A saved search's alerts setting: an alert soon after each new listing."
                )
            case .daily:
                LocalizedStringResource(
                    "Daily", bundle: #bundle, comment: "A saved search's alerts setting: new listings once a day."
                )
            case .weekly:
                LocalizedStringResource(
                    "Weekly", bundle: #bundle, comment: "A saved search's alerts setting: new listings once a week."
                )
            }
        }

        /// A price's period, as the posting form offers it.
        @usableFromInline
        static func period(_ period: Listing.Pricing.Period) -> LocalizedStringResource {
            switch period {
            case .hour:
                LocalizedStringResource(
                    "Per hour", bundle: #bundle, comment: "An option in a listing form: the price is for each hour."
                )
            case .day:
                LocalizedStringResource(
                    "Per day", bundle: #bundle, comment: "An option in a listing form: the price is for each day."
                )
            case .week:
                LocalizedStringResource(
                    "Per week", bundle: #bundle, comment: "An option in a listing form: the price is for each week."
                )
            case .month:
                LocalizedStringResource(
                    "Per month", bundle: #bundle, comment: "An option in a listing form: the price is for each month."
                )
            case .year:
                LocalizedStringResource(
                    "Per year", bundle: #bundle, comment: "An option in a listing form: the price is for each year."
                )
            }
        }

        /// What a saved heart that couldn't change says.
        @usableFromInline
        static func savingFailed(_ isSaving: Bool, _ error: ListingsError) -> LocalizedStringResource {
            switch (isSaving, error) {
            case (true, .limitReached):
                LocalizedStringResource(
                    "Your saved listings are full", bundle: #bundle,
                    comment: "A short note: the person saved as many listings as they may, so this one wasn't saved."
                )
            case (true, _):
                LocalizedStringResource(
                    "Couldn't save the listing", bundle: #bundle,
                    comment: "A short note: the person's save of a listing failed, and its heart went back."
                )
            case (false, _):
                LocalizedStringResource(
                    "Couldn't remove the listing from saved", bundle: #bundle,
                    comment: "A short note: unsaving a listing failed, and its heart went back to saved."
                )
            }
        }
    }
}
