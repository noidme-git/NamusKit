import SwiftUI

/// The kit's words for browsing what an app offers: "Filters", the filters people narrow results by, as the button
/// that opens them and the sheet of them both say it, and "Photos", VoiceOver's name for the photos people swipe
/// through, as a product's gallery and a person's both call them. Each is declared here once, so it keeps one entry in
/// the kit's catalogue.
extension KitWords {
    /// "Filters": the button above results that opens the filters people narrow them by, and the title of the sheet of
    /// those filters.
    static var filters: LocalizedStringResource {
        LocalizedStringResource(
            "Filters",
            bundle: #bundle,
            comment: """
                The filters people narrow results by: the name of the button above the results that opens them, and \
                the title of the sheet that shows them all.
                """
        )
    }

    /// "Photos": VoiceOver's name for the photos people swipe through one at a time, a product's or a person's.
    static var photos: LocalizedStringResource {
        LocalizedStringResource(
            "Photos",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the photos and videos that a person swipes through one at a time: a product's \
                or a listing's, and those on a person's profile.
                """
        )
    }
}
