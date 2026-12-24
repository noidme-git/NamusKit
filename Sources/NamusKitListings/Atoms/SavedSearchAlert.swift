import Foundation

/// New listings that match a saved search, found by ``ListingCenter/checkSavedSearches()``, for the app to tell the
/// person of in its own words, such as in a notification through NamusKitNotifications.
///
/// Its search's name and query, and its listings, are the person's data: code that logs writes only counts and
/// identifiers, redacted.
public struct SavedSearchAlert: Sendable, Hashable {
    /// The search the listings match, as it stood when they were found.
    public var search: SavedSearch
    /// The new listings, newest first: posted since the person saved the search or last looked at its results, none
    /// of them the person's own, and none in an alert of the search before. How many there are is how many are new,
    /// up to the newest hundred.
    public var listings: [Listing]

    /// Creates an alert.
    ///
    /// - Parameters:
    ///   - search: The search the listings match.
    ///   - listings: The new listings, newest first.
    public init(search: SavedSearch, listings: [Listing]) {
        self.search = search
        self.listings = listings
    }
}
