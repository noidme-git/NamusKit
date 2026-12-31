import Foundation
import NamusKitModeration

extension ListingWords {
    /// The reasons a listing may be reported for, as the item reasons of a NamusKitModeration `ReportCatalogue`: the
    /// fallback an app gives its report desk, such as NamusKitModerationNostr's `CatalogueSource`, when it has no
    /// catalogue of its own and the operator publishes none.
    ///
    /// ```swift
    /// let catalogue = CatalogueSource(
    ///     pool: pool, operators: [operatorKey], languages: Locale.preferredLanguages,
    ///     fallback: ListingWords.reportCatalogue(), store: files
    /// )
    /// ```
    ///
    /// It lists six reasons, for items alone, in this order: "scam", "prohibited", "offensive", "wrong-category",
    /// "unavailable", and "other", Something else, which alone asks the person to say what's wrong. Each title is the
    /// kit's own word, from its catalogue, in `locale`'s language, so a report sheet shows them as the operator's
    /// catalogue's are shown. A report names its reason by the identifier, which an operator's own catalogue may list
    /// in its own words.
    ///
    /// - Parameter locale: The language of the titles; the person's by default.
    public static func reportCatalogue(locale: Locale = .current) -> ReportCatalogue {
        ReportCatalogue(
            version: 1,
            issuedDate: Date(timeIntervalSince1970: 0),
            reasons: Standard.reportReasons.map { reason in
                guard let id = ReportCatalogue.Reason.ID(rawValue: reason.id) else {
                    preconditionFailure("The kit's report reasons have identifiers a catalogue takes.")
                }
                var title = reason.title
                title.locale = locale
                return ReportCatalogue.Reason(
                    id: id, title: String(localized: title), subjects: [.item], requiresDetails: reason.requiresDetails
                )
            }
        )
    }
}
