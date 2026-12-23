import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

/// Every word the listings kits show that the backend doesn't give: a listing's states, the owner's moves, what the
/// fields a listing always has are called, what each problem with a field says, the reasons a listing is reported
/// for, how often a saved search alerts, the price's periods, and what a saved heart says when it couldn't change.
///
/// ``standard`` has them all, in the kit's own catalogue, in every language the kits ship. An app replaces any group
/// with its own words, and keeps the rest:
///
/// ```swift
/// var words = ListingWords.standard
/// words.state = { state, outcome in
///     state == .paused ? "Reserved" : ListingWords.standard.state(state, outcome)
/// }
/// ```
///
/// Words the backend gives, such as an attribute's title, an option's, or the message of a change it refused, are
/// shown as they are, never asked for here.
public struct ListingWords: Sendable {
    /// What a listing's state is called, as its owner's list and its page show it: a closed listing is "Sold" when
    /// its deal went through, given the closing's outcome.
    public var state: @Sendable (Listing.State, Listing.Closing.Outcome?) -> LocalizedStringResource

    /// What a move's button says, in title case, such as "Mark as Sold"; nil for a move the kit has no word for. The
    /// standard words have one for each of the owner's moves, and none for the moderators' or time's.
    public var move: @Sendable (Listing.Move) -> LocalizedStringResource?

    /// What a field a listing always has is called, as its form labels it: its category, title, details, price,
    /// photos or locality. An attribute is called by its title, as the backend gives it; this names one only where
    /// the catalogue held lacks it.
    public var fieldName: @Sendable (ListingField) -> LocalizedStringResource

    /// What a problem says under its field and in a form's summary, and how to put it right. A change the backend
    /// refused with a message of its own shows that message instead.
    public var problem: @Sendable (ListingProblem) -> LocalizedStringResource

    /// The reasons a person may report a listing for, in order, each identified by the
    /// ``NamusKitListings/ListingReport/reasonID`` the backend receives; one that needs words written as well, such
    /// as "Something else", says so with `requiresDetails`.
    public var reportReasons: [ReportForm.Reason]

    /// How often a saved search alerts, as its setting offers it.
    public var alerts: @Sendable (SavedSearch.Alerts) -> LocalizedStringResource

    /// A price's period, as the posting form offers it, such as "Per month". A price shown with its period, such as
    /// "/month", is NamusKitUI's.
    public var period: @Sendable (Listing.Pricing.Period) -> LocalizedStringResource

    /// What a saved heart says when it couldn't change: whether it was saving, and why.
    public var savingFailed: @Sendable (_ isSaving: Bool, ListingsError) -> LocalizedStringResource

    /// Creates the words, taking the standard ones for any group not given.
    ///
    /// - Parameters:
    ///   - state: What each state is called.
    ///   - move: What each move's button says; nil for a move with no word.
    ///   - fieldName: What each field a listing always has is called.
    ///   - problem: What each problem says.
    ///   - reportReasons: The reasons a listing may be reported for.
    ///   - alerts: How often a saved search alerts.
    ///   - period: A price's period, as an option.
    ///   - savingFailed: What a saved heart that couldn't change says.
    public init(
        state: @escaping @Sendable (Listing.State, Listing.Closing.Outcome?) -> LocalizedStringResource
            = Standard.state,
        move: @escaping @Sendable (Listing.Move) -> LocalizedStringResource? = Standard.move,
        fieldName: @escaping @Sendable (ListingField) -> LocalizedStringResource = Standard.fieldName,
        problem: @escaping @Sendable (ListingProblem) -> LocalizedStringResource = Standard.problem,
        reportReasons: [ReportForm.Reason] = Standard.reportReasons,
        alerts: @escaping @Sendable (SavedSearch.Alerts) -> LocalizedStringResource = Standard.alerts,
        period: @escaping @Sendable (Listing.Pricing.Period) -> LocalizedStringResource = Standard.period,
        savingFailed: @escaping @Sendable (Bool, ListingsError) -> LocalizedStringResource = Standard.savingFailed
    ) {
        self.state = state
        self.move = move
        self.fieldName = fieldName
        self.problem = problem
        self.reportReasons = reportReasons
        self.alerts = alerts
        self.period = period
        self.savingFailed = savingFailed
    }

    /// The kit's own words, from its catalogue.
    public static let standard = ListingWords()
}
