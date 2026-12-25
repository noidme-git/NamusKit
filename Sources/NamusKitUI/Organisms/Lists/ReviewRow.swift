import NamusKitCore
import SwiftUI

/// One person's review of something: their rating, its title and words, who wrote it and when, what was verified
/// about them, their photos, how many people it helped, and ways to say it helped and to report it.
///
/// The row draws the app's ``ReviewSummary`` as it is: the rating as a ``RatingIndicator``'s symbols, the title, then
/// the writer, the date and a ``VerificationBadge`` with its words; the words cut to a few lines with "Read More"; and
/// the photos in a strip of small pictures. A tap on a photo shows the review's photos full screen, from that one, to
/// zoom into and to change between, with a swipe or their small pictures under them. A tap on a video asks the app to
/// play it, through `onPlayVideo`, as a ``ProductGallery``'s page does; without it, a video's frame shows full screen
/// as a photo does. Full screen plays
/// nothing, even given `onPlayVideo`: a video chosen there shows as its frame, and a hidden one opens there with its
/// lock, never asking the app to play it. Given `isHelpful`, a "Helpful" chip counts the person among those the review
/// helped while it's on, and the count, "12 people found this helpful", follows at once. Given `onReport`, a "Report"
/// button asks the app to report it; once the app says the person has, "Reported" takes its place.
///
/// ```swift
/// ReviewRow(review, isHelpful: $isHelpful) {
///     reporting = review
/// }
/// ```
///
/// - States: with or without a title, words or photos; verified or not; with the variant reviewed or without;
///   helpful to others, and to this person; reported.
/// - Interactions: "Read More" and "Read Less"; Helpful on and off; a tap on a photo, which opens it full screen, or
///   on a video, which the app plays where it can; Report.
///
/// The variant the writer reviewed, such as "Size M, Navy", shows as a caption under the writer and the date.
///
/// VoiceOver reads the rating, the title, the writer, the date, the badge and the variant as one heading, so the
/// headings rotor moves from review to review; then the words whole; each photo as a button read as a gallery's small
/// picture is, by its kind, its image's label and its place, "Photo, The shirt, worn, 2 of 3"; the count, Helpful as a
/// toggle, and Report. Each control is its own element, which Voice Control and Full Keyboard Access reach by its name.
/// The words wrap at every text size, the parts under the rating and the buttons wrap onto the next line where they
/// don't fit, and every part starts at the leading edge, so it mirrors in right-to-left languages. Its spacing and its
/// photos come from ``ReviewRowTokens`` and the theme.
///
/// It writes to the log under "ui.review-row", at info: a person turning Helpful on or off, opening a photo or asking
/// to play a video, with its index, and tapping Report, each with the review's identifier redacted. Never its words,
/// its writer, its variant or its photos.
/// Its parts write their own: the words shown whole or cut, the chip's taps, the photos' loads and zooms, and the
/// small pictures tapped full screen.
///
/// Don't use it for what something was rated in sum: that's a ``RatingBreakdown``. Don't use it to write a review:
/// that's the app's form, with a ``RatingPicker``.
///
/// - Made of: a ``RatingIndicator`` in its symbols style, the title and the writer in text roles, a ``TimestampText``,
///   a ``VerificationBadge``, an ``ExpandableText``, a strip of ``LoadedImage`` buttons each marked with an ``Icon``
///   while it's a video, a `Toggle` in the ``ChipToggleStyle``, a button in the ``TextButtonStyle``, in
///   ``FlowStack``s, the header with a ``TextMarkGrowth`` at its sides; full screen, a ``MediaViewer``.
/// - Used by: an app's product, place and seller reviews.
public struct ReviewRow: View {
    private let review: ReviewSummary
    @Binding private var isHelpful: Bool
    private let offersHelpful: Bool
    private let onReport: (() -> Void)?
    private let onPlayVideo: ((Int) -> Void)?

    /// Creates a review's row.
    ///
    /// - Parameters:
    ///   - review: What the row shows.
    ///   - isHelpful: Whether the person reading found the review helpful, which the Helpful chip changes; nil, the
    ///     default, shows no chip, as on the person's own review.
    ///   - onReport: What Report does, such as opening the app's report form; nil, the default, shows no Report, as on
    ///     the person's own review.
    ///   - onPlayVideo: Plays the video at an index of the review's photos, as the app plays videos; nil, the default,
    ///     shows a video's frame full screen as a photo.
    public init(
        _ review: ReviewSummary,
        isHelpful: Binding<Bool>? = nil,
        onReport: (() -> Void)? = nil,
        onPlayVideo: ((Int) -> Void)? = nil
    ) {
        self.review = review
        _isHelpful = isHelpful ?? .constant(false)
        offersHelpful = isHelpful != nil
        self.onReport = onReport
        self.onPlayVideo = onPlayVideo
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isShowingPhotos = false
    @State private var shownPhoto = 0

    /// The row, and its photos full screen while they're open.
    public var body: some View {
        let metrics = ReviewRowMetrics(theme.components.reviewRow, in: theme)
        let events = ReviewRowEvents(log: log)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            header
            if let words = review.body {
                ExpandableText(words)
            }
            if !review.photos.isEmpty {
                ThumbnailRow(
                    items: review.photos,
                    selection: nil,
                    side: metrics.photoSide,
                    spacing: metrics.photoSpacing
                ) { index in
                    ReviewRowLook.open(index, of: review, onPlayVideo: onPlayVideo, events: events) { index in
                        shownPhoto = index
                        isShowingPhotos = true
                    }
                }
            }
            footer(events: events)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentsFullScreen(isPresented: $isShowingPhotos) {
            // Closing writes nothing: the photos' zoom writes its own.
        } content: {
            MediaViewer(gallery: review.photos, selection: $shownPhoto) {
                isShowingPhotos = false
            }
        }
    }

    /// The rating, the title, and the writer, the date and the badge under them, wrapping where they don't fit, then
    /// the variant reviewed: one heading for VoiceOver, read in that order.
    private var header: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            RatingIndicator(ReviewRowLook.rating(of: review), style: .symbols)
            if let title = review.title {
                title
                    .textRole(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowStack(spacing: \.xSmall) {
                review.author
                    .textRole(.secondary)
                TimestampText(review.date, style: .date)
                    .textRole(.secondary)
                if let verification = review.verification {
                    VerificationBadge(verification, showsCaption: true)
                }
            }
            if let variant = review.variant {
                variant
                    .textRole(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // At the sides, what the room grows by, for the side bearings of words that meet them at larger text sizes;
        // above and below, the row's spacing parts it from the rest.
        .textMarkGrowth(.horizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        .viewAccessibility(ReviewRowLook.headerAccessibility)
    }

    /// How many people the review helped, then Helpful and Report, or Reported, wrapping where they don't fit.
    @ViewBuilder
    private func footer(events: ReviewRowEvents) -> some View {
        let count = ReviewRowLook.helpfulCount(of: review, isHelpful: isHelpful)
        let report = ReviewRowLook.reportOffer(isReported: review.isReported, canReport: onReport != nil)
        HelpfulCountLine(count: count)
        if offersHelpful || report != nil {
            FlowStack(spacing: \.small) {
                if offersHelpful {
                    HelpfulChip(isOn: ReviewRowLook.helpful($isHelpful, id: review.id, events: events))
                }
                switch report {
                case .button:
                    Button {
                        ReviewRowLook.report(id: review.id, events: events) {
                            onReport?()
                        }
                    } label: {
                        Text(ReviewRowLook.reportWords)
                    }
                    .buttonStyle(TextButtonStyle())
                case .reported:
                    Text(ReviewRowLook.reportedWords)
                        .textRole(.secondary)
                case nil:
                    EmptyView()
                }
            }
        }
    }
}

#Preview("Review row") {
    @Previewable @State var isHelpful = false
    let review = ReviewSummary(
        id: "review-1",
        rating: 4,
        title: Text(verbatim: "Fits well"),
        body: Text(verbatim: String(repeating: "Soft cotton that keeps its shape after washing. ", count: 5)),
        author: Text(verbatim: "Asha"),
        date: Date(timeIntervalSince1970: 1_796_000_000),
        verification: .purchase,
        photos: [
            GalleryItem(id: "worn", image: ImageReference(id: "worn")),
            GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(12)))
        ],
        otherHelpfulCount: 12
    )
    ThemesPreview {
        ReviewRow(review, isHelpful: $isHelpful) {}
            .frame(width: 340)
    }
}
