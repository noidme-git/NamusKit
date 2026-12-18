import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ReviewRowTests {
    typealias Written = LogCoverageTests.Written

    /// Two photos: one the app labelled, one it didn't.
    static let photos = [
        GalleryItem(
            id: "worn",
            image: ImageReference(id: "worn", accessibilityLabel: Text(verbatim: "The shirt, worn"))
        ),
        GalleryItem(id: "label", image: ImageReference(id: "label"))
    ]

    /// When the review was written: a fixed moment, so no test reads the clock.
    static let written = Date(timeIntervalSince1970: 1_765_000_000)

    /// Four stars from a verified buyer, with a title, words and two photos, which twelve others found helpful.
    static let review = ReviewSummary(
        id: "review-1",
        rating: 4,
        title: Text(verbatim: "Fits well"),
        body: Text(verbatim: "Soft cotton that keeps its shape after washing."),
        author: Text(verbatim: "Asha"),
        date: written,
        verification: .purchase,
        photos: photos,
        otherHelpfulCount: 12
    )

    @Test("Its rating is one person's, on the review's scale, read as Rated 4 out of 5 and never as no ratings yet")
    func rating() {
        let rating = ReviewRowLook.rating(of: Self.review)
        #expect(rating == RatingSummary(average: 4, count: 1))
        let words = AccessibilityWords(RatingIndicatorLook.accessibility(rating, style: .symbols))
        #expect(words.label == "Rated 4 out of 5")
        #expect(words.value == nil)
        var outOfTen = Self.review
        outOfTen.rating = 12
        outOfTen.maximum = 10
        #expect(ReviewRowLook.rating(of: outOfTen) == RatingSummary(average: 10, count: 1, maximum: 10))
    }

    @Test("The people it helped count this person while Helpful is on, never fewer than none, in the count's form")
    func helpfulCount() {
        #expect(ReviewRowLook.helpfulCount(of: Self.review, isHelpful: false) == 12)
        #expect(ReviewRowLook.helpfulCount(of: Self.review, isHelpful: true) == 13)
        var unhelped = Self.review
        unhelped.otherHelpfulCount = -2
        #expect(ReviewRowLook.helpfulCount(of: unhelped, isHelpful: false) == 0)
        #expect(ReviewRowLook.helpfulCount(of: unhelped, isHelpful: true) == 1)
        let one = ViewAccessibility.Words.kit(ReviewRowLook.helpfulCountWords(1))
        #expect(one.english == "1 person found this helpful")
        let many = ViewAccessibility.Words.kit(ReviewRowLook.helpfulCountWords(1_204))
        #expect(many.english == "1,204 people found this helpful")
    }

    /// The count's name read as the app's own total, which often holds the person reading once they've said the
    /// review helped them, and the row then counted them twice.
    @Test("An app's total that holds the person reading, less them, shows that total with Helpful on and one fewer off")
    func helpfulTotalWithTheReader() {
        let helpfulVotes = 13
        let isHelpfulToMe = true
        var review = Self.review
        review.otherHelpfulCount = helpfulVotes - (isHelpfulToMe ? 1 : 0)
        #expect(ReviewRowLook.helpfulCount(of: review, isHelpful: isHelpfulToMe) == helpfulVotes)
        #expect(ReviewRowLook.helpfulCount(of: review, isHelpful: false) == helpfulVotes - 1)
    }

    @Test("A person turning Helpful on or off is written at info, then the app's binding takes it")
    func helpful() {
        let log = ComponentLog()
        let isHelpful = HeldValue(false)
        let toggle = ReviewRowLook.helpful(isHelpful.binding, id: Self.review.id, events: ReviewRowEvents(log: log.log))
        toggle.wrappedValue = true
        #expect(isHelpful.value)
        toggle.wrappedValue = false
        #expect(!isHelpful.value)
        #expect(log.written == [
            Written(.info, "helpfulToggled review=<redacted> isOn=true"),
            Written(.info, "helpfulToggled review=<redacted> isOn=false")
        ])
    }

    @Test("Report shows where the app takes reports, and Reported once the person has reported it")
    func reportOffer() {
        #expect(ReviewRowLook.reportOffer(isReported: false, canReport: true) == .button)
        #expect(ReviewRowLook.reportOffer(isReported: true, canReport: true) == .reported)
        #expect(ReviewRowLook.reportOffer(isReported: true, canReport: false) == .reported)
        // The person's own review, which they can't report.
        #expect(ReviewRowLook.reportOffer(isReported: false, canReport: false) == nil)
    }

    @Test("Report and a photo opened are written at info with the review redacted, never its words or identifier")
    func events() {
        let log = ComponentLog()
        let events = ReviewRowEvents(log: log.log)
        var reports = 0
        ReviewRowLook.report(id: Self.review.id, events: events) {
            reports += 1
        }
        events.photoOpened(id: Self.review.id, index: 1)
        #expect(reports == 1)
        #expect(log.written == [
            Written(.info, "reportTapped review=<redacted>"),
            Written(.info, "photoOpened review=<redacted> index=1")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == ReviewRowEvents.category })
        #expect(!log.sink.entries.contains { $0.message.contains("review-1") })
    }

    @Test("As drawn, the header is one heading, each photo a button and Helpful a toggle, offered where the app asks")
    func drawnReading() {
        let applied = AppliedAccessibilityReading.values(
            in: ReviewRow(Self.review, isHelpful: .constant(false)) {}.frame(width: 360)
        )
        #expect(applied.contains(ReviewRowLook.headerAccessibility))
        #expect(applied.contains(
            RatingIndicatorLook.accessibility(ReviewRowLook.rating(of: Self.review), style: .symbols)
        ))
        let labelled = ThumbnailStripLook.accessibility(Self.reading(0), at: 0, of: 2, isSelected: false)
        #expect(AccessibilityWords(labelled).label == "Photo")
        #expect(AccessibilityWords(labelled).value == "The shirt, worn, 1 of 2")
        #expect(applied.contains(labelled))
        #expect(applied.contains(ThumbnailStripLook.accessibility(Self.reading(1), at: 1, of: 2, isSelected: false)))
        #expect(applied.contains(ChipToggle.accessibility(isOn: false)))
        // Without the app's binding, as on the person's own review, there's no Helpful.
        let own = AppliedAccessibilityReading.values(in: ReviewRow(Self.review).frame(width: 360))
        #expect(own.contains(ReviewRowLook.headerAccessibility))
        #expect(!own.contains(ChipToggle.accessibility(isOn: false)))
    }

    @Test("VoiceOver's activation of a photo opens it, written with its index")
    func openPhoto() throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(ReviewRow(Self.review).frame(width: 360).log(log.log))
        try drawn.activate {
            $0 == ThumbnailStripLook.accessibility(Self.reading(1), at: 1, of: 2, isSelected: false)
        }
        #expect(log.written.contains(Written(.info, "photoOpened review=<redacted> index=1")))
    }

    /// How the photo at `index` reads as drawn in the tests, where there's no loader: by its image's label alone.
    static func reading(_ index: Int) -> GalleryItemReading {
        GalleryItemReading(photos[index], stage: .loading, hasLoader: false)
    }

    /// A twelve-second video the person took of the shirt.
    static let clip = GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(12)))

    /// The review with its two photos and, third, the video.
    static var withVideo: ReviewSummary {
        var review = review
        review.photos.append(clip)
        return review
    }

    /// A review's video showed its frame full screen even where the app plays videos, while a gallery's page asked
    /// the app to play it: one item, two rules.
    @Test("A tap on a video asks the app to play it by its index, as a gallery's page does; else it opens full screen")
    func openVideo() {
        let log = ComponentLog()
        let events = ReviewRowEvents(log: log.log)
        var played: [Int] = []
        var shown: [Int] = []
        let play: (Int) -> Void = { played.append($0) }
        ReviewRowLook.open(2, of: Self.withVideo, onPlayVideo: play, events: events) { shown.append($0) }
        #expect(played == [2])
        #expect(shown.isEmpty)
        // Where the app plays no videos, the video's frame opens full screen, as a photo does.
        ReviewRowLook.open(2, of: Self.withVideo, onPlayVideo: nil, events: events) { shown.append($0) }
        // A photo opens full screen, even where the app plays videos.
        ReviewRowLook.open(0, of: Self.withVideo, onPlayVideo: play, events: events) { shown.append($0) }
        // A photo the app has just taken away opens nothing.
        ReviewRowLook.open(3, of: Self.withVideo, onPlayVideo: play, events: events) { shown.append($0) }
        // A video the person may not see yet opens full screen with its lock, as a hidden photo does: never played.
        var hidden = Self.withVideo
        hidden.photos[2].image = nil
        ReviewRowLook.open(2, of: hidden, onPlayVideo: play, events: events) { shown.append($0) }
        #expect(played == [2])
        #expect(shown == [2, 0, 2])
        #expect(log.written == [
            Written(.info, "videoTapped review=<redacted> index=2"),
            Written(.info, "photoOpened review=<redacted> index=2"),
            Written(.info, "photoOpened review=<redacted> index=0"),
            Written(.info, "photoOpened review=<redacted> index=2")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("review-1") || $0.message.contains("clip") })
    }

    @Test("VoiceOver's activation of a video, where the app plays videos, asks the app to play it")
    func activateVideo() throws {
        let log = ComponentLog()
        var played: [Int] = []
        let drawn = DrawnAccessibility(
            ReviewRow(Self.withVideo, onPlayVideo: { played.append($0) }).frame(width: 360).log(log.log)
        )
        let video = GalleryItemReading(Self.clip, stage: .loading, hasLoader: false)
        try drawn.activate {
            $0 == ThumbnailStripLook.accessibility(video, at: 2, of: 3, isSelected: false)
        }
        #expect(played == [2])
        #expect(log.written.contains(Written(.info, "videoTapped review=<redacted> index=2")))
    }

    @Test(
        "The title starts at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        var review = Self.review
        review.title = ComponentDirection.probe(ComponentDirection.red)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: ReviewRow(review, isHelpful: .constant(true)) {}.frame(width: 360),
            family: family,
            direction: direction
        )
    }

    /// On a ten-step scale, as some apps rate on, the rating's symbols are the row's widest part at the largest
    /// sizes on a phone, where they wrap rather than draw past the row.
    @Test(
        "The title in each script shows whole, wrapping at the largest sizes, and a ten-step rating fits too",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ReviewRow(
                ReviewSummary(
                    id: "r",
                    rating: 9,
                    maximum: 10,
                    title: title,
                    author: Text(verbatim: "Asha"),
                    date: Self.written
                ),
                isHelpful: .constant(false)
            ) {}
        }
    }

    @Test("Its spacing and photos come from its tokens over the theme's, the photos never under the minimum tap area")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ReviewRowMetrics(ReviewRowTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.photoSide == ThumbnailStripLook.side(nil, in: theme))
        #expect(standard.photoSide >= HitArea.minimumSize)
        #expect(standard.photoSpacing == theme.spacing.xSmall)
        // A side under the minimum tap area is drawn at it, as the gallery's small pictures are: one rule for both.
        #expect(ReviewRowMetrics(ReviewRowTokens(photoSide: 20), in: theme).photoSide == HitArea.minimumSize)
        let custom = ReviewRowMetrics(ReviewRowTokens(spacing: 10, photoSide: 72, photoSpacing: 4), in: theme)
        #expect(custom.spacing == TokenSafety.length((10 * theme.density.scale).rounded()))
        #expect(custom.photoSide == TokenSafety.length((72 * theme.density.scale).rounded()))
        #expect(custom.photoSpacing == TokenSafety.length((4 * theme.density.scale).rounded()))
    }
}
