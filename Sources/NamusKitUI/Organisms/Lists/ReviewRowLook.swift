import NamusKitCore
import SwiftUI

/// What a review's row reads as, the rating and the count it shows, what its Helpful and Report do, and its words.
///
/// Pure value code but ``helpful(_:id:events:)``, ``report(id:events:handler:)`` and
/// ``open(_:of:onPlayVideo:events:showPhotos:)``, which write to the log.
enum ReviewRowLook {
    /// What the row shows for reporting the review.
    enum ReportOffer: Equatable {
        /// A Report button.
        case button
        /// "Reported", once the person has reported it.
        case reported
    }

    /// What VoiceOver hears of the row's heading: one element joining the rating, the title, the writer, the date and
    /// the badge, as a heading, so the headings rotor moves from review to review.
    static let headerAccessibility = ViewAccessibility(element: .combined, traits: .isHeader)

    /// The review's rating as one person's: their rating, given once, on the review's scale, which the rating
    /// indicator pulls onto the scale where it's off it.
    static func rating(of review: ReviewSummary) -> RatingSummary {
        RatingSummary(average: Double(review.rating), count: 1, maximum: review.maximum)
    }

    /// How many people the review helped, as the row shows it: the others, never fewer than none, and the person
    /// reading while their Helpful is on.
    static func helpfulCount(of review: ReviewSummary, isHelpful: Bool) -> Int {
        max(review.otherHelpfulCount, 0) + (isHelpful ? 1 : 0)
    }

    /// What the row shows for reporting: "Reported" once the person has reported the review, a Report button where
    /// the app takes reports (`canReport`), and nothing otherwise, as on the person's own review.
    static func reportOffer(isReported: Bool, canReport: Bool) -> ReportOffer? {
        if isReported {
            return .reported
        }
        return canReport ? .button : nil
    }

    /// `isHelpful`, as the Helpful chip changes it: each change a person makes is written to `events`, with the
    /// review's `id` redacted, before the app's binding takes it.
    static func helpful(_ isHelpful: Binding<Bool>, id: String, events: ReviewRowEvents) -> Binding<Bool> {
        Binding {
            isHelpful.wrappedValue
        } set: { isOn in
            events.helpfulToggled(id: id, isOn: isOn)
            isHelpful.wrappedValue = isOn
        }
    }

    /// What Report does: writes the tap, with the review's `id` redacted, then runs the app's `handler`.
    static func report(id: String, events: ReviewRowEvents, handler: () -> Void) {
        events.reportTapped(id: id)
        handler()
    }

    /// What a tap on the review's photo at `index` does, by the item's one rule, as a gallery's page does
    /// (``GalleryItem/opening(canPlayVideo:)``): a video the app plays is written and asked of `onPlayVideo`; a photo,
    /// or a video the app doesn't play, is written and shows the photos full screen from it, through `showPhotos`.
    /// Each is written with the review's identifier redacted. An index past the review's photos opens nothing.
    static func open(
        _ index: Int,
        of review: ReviewSummary,
        onPlayVideo: ((Int) -> Void)?,
        events: ReviewRowEvents,
        showPhotos: (Int) -> Void
    ) {
        guard review.photos.indices.contains(index) else { return }
        switch review.photos[index].opening(canPlayVideo: onPlayVideo != nil) {
        case .playVideo:
            events.videoTapped(id: review.id, index: index)
            onPlayVideo?(index)
        case .showFullScreen:
            events.photoOpened(id: review.id, index: index)
            showPhotos(index)
        }
    }

    /// "Helpful": the chip a person turns on when a review helped them.
    static var helpfulWords: LocalizedStringResource {
        LocalizedStringResource(
            "Helpful",
            bundle: #bundle,
            comment: """
                A chip under a review, or under an answer to a question about a product, that the person turns on \
                when it helped them, which counts them among the people it helped, and turns off again.
                """
        )
    }

    /// "12 people found this helpful": how many people a review helped, in the form the count needs.
    static func helpfulCountWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) people found this helpful",
            bundle: #bundle,
            comment: """
                Under a review, or an answer to a question about a product: how many people said it helped them, the \
                person reading among them once they have, such as 12 people found this helpful.
                """
        )
    }

    /// "Report": the button that asks the app to report a review.
    static var reportWords: LocalizedStringResource {
        LocalizedStringResource(
            "Report",
            bundle: #bundle,
            comment: """
                The button under a review, or a question about a product, that starts reporting it to the app's \
                moderators, such as for abuse or for not being about the product.
                """
        )
    }

    /// "Reported": what shows in place of Report once the person has reported the review.
    static var reportedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Reported",
            bundle: #bundle,
            comment: "Shown under a review in place of its Report button once the person has reported it."
        )
    }
}

/// What a review's row writes to the log, under "ui.review-row": a person turning Helpful on or off, opening a photo,
/// asking to play a video and reporting the review, each with the review's identifier redacted. Never its words, its
/// writer or its photos; its parts write their own.
struct ReviewRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.review-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person turned Helpful on or off on the review `id`.
    func helpfulToggled(id: String, isOn: Bool) {
        log.info("helpfulToggled review=\(redacted: id) isOn=\(isOn)")
    }

    /// A person opened the photo at `index` of the review `id`, from the row or from the photos shown full screen.
    func photoOpened(id: String, index: Int) {
        log.info("photoOpened review=\(redacted: id) index=\(index)")
    }

    /// A person asked to play the video at `index` of the review `id`.
    func videoTapped(id: String, index: Int) {
        log.info("videoTapped review=\(redacted: id) index=\(index)")
    }

    /// A person tapped Report on the review `id`.
    func reportTapped(id: String) {
        log.info("reportTapped review=\(redacted: id)")
    }
}

/// A review row's lengths where it's drawn: its tokens over the theme's.
struct ReviewRowMetrics: Hashable {
    /// The space between the row's parts: its heading, its words, its photos and its buttons.
    let spacing: CGFloat
    /// The side of each of its photos, never under the minimum tap area.
    let photoSide: CGFloat
    /// The space between its photos.
    let photoSpacing: CGFloat

    /// The metrics of a row with `tokens` in `theme`.
    init(_ tokens: ReviewRowTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        photoSide = ThumbnailStripLook.side(tokens.photoSide, in: theme)
        photoSpacing = TokenSafety.spacing(tokens.photoSpacing, in: theme, standard: theme.spacing.xSmall)
    }
}
