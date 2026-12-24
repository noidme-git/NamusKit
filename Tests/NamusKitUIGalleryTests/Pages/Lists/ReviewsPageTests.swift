import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A product's reviews: every review, the most helpful first; a star level and a topic to filter by, each topic with
/// how many reviews mention it, the star level a token that removes it; other orders; filters that match nothing, and
/// no reviews yet; marking a review helpful and reporting one; writing one; what each state writes (never a review's
/// words); and its drawing in both directions and at the largest text size.
@MainActor
struct ReviewsPageTests {
    /// What a log must never hold: the reviews' titles, words and writers, and the shop's own words.
    private static var hidden: [String] {
        SampleShop.reviewSamples.flatMap { [$0.title, $0.body, $0.author].compactMap(\.self) } + PageChecks.shopWords
    }

    @Test("Every review shows, the most helpful first")
    func mostHelpful() {
        let list = ReviewList(.reviews)
        #expect(list.shown.map(\.id) == ["r1", "r6", "r5", "r8", "r2", "r4", "r9", "r10", "r3", "r7"])
        #expect(list.phase == .loaded)
        #expect(!list.isFiltered)
    }

    @Test("Choosing a star level shows only its reviews, and clearing it shows them all again")
    func stars() {
        var list = ReviewList(.reviews)
        list.stars = 5
        #expect(list.shown.map(\.id) == ["r1", "r5", "r9", "r3"])
        #expect(list.isFiltered)
        list.stars = nil
        #expect(list.shown.count == SampleShop.reviewSamples.count)
        #expect(ReviewList(.filtered).shown.map(\.id) == ["r2", "r10", "r7"])
    }

    @Test("A topic shows the reviews that mention it, and each topic says how many do")
    func topics() {
        var list = ReviewList(.reviews)
        #expect(list.topicOptions.map(\.id) == ["fit", "fabric", "colour", "length", "washing"])
        #expect(list.topicOptions.map(\.count) == [5, 4, 3, 2, 2])
        list.topic = "washing"
        #expect(list.shown.map(\.id) == ["r1", "r6"])
        list.stars = 2
        #expect(list.shown.map(\.id) == ["r6"], "a topic and a star level both apply")
        #expect(ReviewList(.topic).shown.map(\.id) == ["r6", "r1"])
    }

    @Test("Reviews sort newest first, or by rating, highest or lowest, the newest first within a star level")
    func sorting() {
        var list = ReviewList(.reviews)
        #expect(ReviewOrder.allCases.map(\.rawValue) == ["helpful", "newest", "highest", "lowest"])
        list.sort = ReviewOrder.newest.rawValue
        #expect(list.shown.map(\.id) == ["r5", "r8", "r1", "r4", "r6", "r9", "r2", "r7", "r3", "r10"])
        list.sort = ReviewOrder.highest.rawValue
        #expect(list.shown.map(\.id) == ["r5", "r1", "r9", "r3", "r2", "r7", "r10", "r4", "r6", "r8"])
        list.sort = ReviewOrder.lowest.rawValue
        #expect(list.shown.map(\.id) == ["r8", "r6", "r4", "r2", "r7", "r10", "r5", "r1", "r9", "r3"])
    }

    @Test("Filters that match nothing leave the list empty, and clearing them shows every review again")
    func noMatches() {
        var list = ReviewList(.noMatches)
        #expect(list.shown.isEmpty)
        #expect(list.phase == .empty)
        #expect(list.isFiltered)
        #expect(list.hasReviews)
        list.clearFilters()
        #expect(list.shown.count == SampleShop.reviewSamples.count)
        #expect(list.phase == .loaded)
    }

    @Test("With no reviews yet there's nothing to filter, and the list is empty")
    func none() {
        let list = ReviewList(.none)
        #expect(list.phase == .empty)
        #expect(!list.hasReviews)
        #expect(list.ratings.isEmpty)
    }

    @Test("A review marked helpful stays marked and stays where it was; a reported one says so")
    func helpfulAndReported() throws {
        var list = ReviewList(.reviews)
        let order = list.shown.map(\.id)
        list[isHelpful: "r4"] = true
        #expect(list[isHelpful: "r4"])
        #expect(list.shown.map(\.id) == order, "marking a review helpful doesn't move it")
        list.report("r6")
        let reported = try #require(list.shown.first { $0.id == "r6" })
        #expect(reported.isReported)
        #expect(list.shown.filter(\.isReported).map(\.id) == ["r6"])
        list[isHelpful: "r4"] = false
        #expect(!list[isHelpful: "r4"])
    }

    /// The star level was cleared only by the breakdown's bars, which the list hides while no review matches: a person
    /// could get every review back, but not undo the stars alone.
    @Test("The star level shows as a token in the filters bar, which removes it alone, even while nothing matches")
    func starsToken() async throws {
        #expect(ReviewList(.noMatches).starsTitle == "1 star")
        #expect(ReviewList(.filtered).starsTitle == "4 stars")
        #expect(ReviewList(.reviews).starsTitle == nil)
        var list = ReviewList(.noMatches)
        list.stars = nil
        #expect(list.topic == "colour")
        #expect(list.phase == .loaded)

        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            ReviewsPage(state: .noMatches).frame(width: PhoneScreen.width, height: PhoneScreen.height).log(log.log)
        )
        func loaded() -> Bool {
            PageChecks.written(log.sink.entries, in: ListTemplateEvents.category)
                .contains(Written(.notice, "phaseChanged phase=loaded"))
        }
        try drawn.activate(named: "Remove Filter 1 star")
        await settle(drawn) { loaded() }
        #expect(loaded(), "the reviews of the topic still chosen show")
        #expect(throws: DrawnAccessibility.Missing.self, "the token goes with the level") {
            try drawn.activate(named: "Remove Filter 1 star")
        }
    }

    /// No reviews yet invited the person to say what they think, with no way to; the breakdown offered none either.
    @Test("No reviews yet offers to write the first, and the breakdown to write one, both the screen's own words")
    func write() {
        #expect(WebsiteGallery.shownWords(in: ReviewsPage(state: .none).body).contains(ReviewsPage.writeTitle))
        #expect(PageChecks.holds("onWrite", in: ReviewsPage(state: .reviews).body))
        #expect(ReviewsPage.writing.title == ReviewsPage.writeTitle)
    }

    @Test("Writing a review's stand-in draws inside a phone's screen, in both directions")
    func writing() throws {
        try PhoneScreen.expectDraws(ReviewsPage.writing)
    }

    @Test("A failed load can be tried again")
    func reload() {
        var list = ReviewList(.failed)
        #expect(list.phase == .failed)
        list.reload()
        #expect(list.phase == .loaded)
        #expect(ReviewList(.loading).phase == .loading)
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries a review's words", arguments: [
        (ReviewsState.reviews, "appeared phase=loaded"),
        (.filtered, "appeared phase=loaded"),
        (.topic, "appeared phase=loaded"),
        (.noMatches, "appeared phase=empty"),
        (.none, "appeared phase=empty"),
        (.loading, "appeared phase=loading"),
        (.failed, "appeared phase=failed")
    ])
    func written(state: ReviewsState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { ReviewsPage(state: state) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: ReviewsState.allCases)
    func draws(state: ReviewsState) throws {
        try PhoneScreen.expectDraws(NavigationStack { ReviewsPage(state: state) })
    }

    @Test(
        "At the largest text size the page still draws inside a phone's screen, in both directions",
        arguments: [ReviewsState.reviews, .noMatches]
    )
    func largestText(state: ReviewsState) throws {
        try PhoneScreen.expectDraws(
            NavigationStack { ReviewsPage(state: state) }.environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("The report form a review opens draws inside a phone's screen, in both directions")
    func reportForm() throws {
        try PhoneScreen.expectDraws(
            ReportSheetContent(
                title: ReviewReport.title,
                question: ReviewReport.question,
                reasons: ReviewReport.reasons,
                canClose: true,
                close: { _ in },
                send: { _, _ in }
            )
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ReviewsPage(state: .reviews).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
