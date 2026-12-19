import NamusKitCore

/// What a rating picker writes to the log, under "ui.rating-picker": each change of the rating, and each rating a
/// person gives or clears, with how. Never the title, the app's words for the ratings, or what's being rated.
struct RatingPickerEvents {
    /// How a person gave a rating.
    enum Source: String, CaseIterable {
        /// A tap on a star.
        case tap
        /// A drag across the stars.
        case drag
        /// A swipe in VoiceOver.
        case accessibility
        /// An arrow key.
        case keyboard
    }

    private let log: Log

    /// The category its entries carry.
    static let category = "ui.rating-picker"

    /// Events written to `log`, under the rating picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The rating changed to `rating`, by a person or by the app.
    func changed(to rating: Int) {
        log.debug("valueChanged value=\(rating)")
    }

    /// A person moved the rating from `previous` to `rating`, by `source`: a rating given, or cleared at 0. A rating
    /// that stays the same writes nothing.
    func personRated(_ rating: Int, from previous: Int, source: Source) {
        guard rating != previous else { return }
        if rating == 0 {
            log.info("cleared source=\(name: source)")
        } else {
            log.info("rated value=\(rating) source=\(name: source)")
        }
    }
}
