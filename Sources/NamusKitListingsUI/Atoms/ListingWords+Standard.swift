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
