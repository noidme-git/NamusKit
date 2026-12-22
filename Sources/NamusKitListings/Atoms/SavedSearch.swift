import Foundation
import NamusKitCore

/// A search a person keeps, to run again and to hear of new listings that match it.
///
/// Its name and query are the person's, so they're personal data: code that logs never writes them.
public struct SavedSearch: Sendable, Hashable, Identifiable, Codable {
    /// The search's identifier, made on the device that saved it.
    public var id: ID
    /// What the search is called: the person's words, or the app's summary of the query.
    public var name: String
    /// What it searches for.
    public var query: ListingQuery
    /// How often the person hears of new listings that match it.
    public var alerts: Alerts
    /// When it was saved.
    public var creationDate: Date
    /// When the person last looked at its results; nil when they haven't.
    public var lastViewedDate: Date?
    /// How many listings match it that are newer than the last look, as the backend counts them; nil when it
    /// doesn't say.
    public var newListingCount: Int?

    /// Creates a saved search.
    ///
    /// - Parameters:
    ///   - id: Its identifier; a new one by default.
    ///   - name: What it's called.
    ///   - query: What it searches for.
    ///   - alerts: How often the person hears of new matches; never by default.
    ///   - creationDate: When it was saved.
    ///   - lastViewedDate: When the person last looked at its results; nil when they haven't.
    ///   - newListingCount: How many matches are newer than the last look; nil when unknown.
    public init(
        id: ID = ID(),
        name: String,
        query: ListingQuery,
        alerts: Alerts = .off,
        creationDate: Date,
        lastViewedDate: Date? = nil,
        newListingCount: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.query = query
        self.alerts = alerts
        self.creationDate = creationDate
        self.lastViewedDate = lastViewedDate
        self.newListingCount = newListingCount
    }

    /// A saved search's identifier, made on the device that saves it, so saving it twice keeps one: 1 to 128 bytes
    /// of UTF-8, compared as it is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a new, random identifier, for a search saved on this device.
        public init() {
            self = .random()
        }

        /// Creates a saved search's identifier from its text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// How often a person hears of new listings that match a saved search.
    public enum Alerts: String, Sendable, Hashable, Codable, CaseIterable {
        /// Never.
        case off
        /// As they come.
        case asTheyCome
        /// Once a day.
        case daily
        /// Once a week.
        case weekly
    }
}
