import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A review's composer draws the parts of a review the app lists, each in the app's words: the rating, a title, the
/// review's words and its photos.
@MainActor
struct ReviewComposerTests {
    /// A field of a review composer whose focus is a part of the review.
    typealias Field = ReviewComposer<ReviewDraft.Part>.Field

    /// A review composer with its own focus, as a form template holds one.
    struct Host: View {
        let fields: [Field]
        @State var draft: ReviewDraft
        @FocusState private var focus: ReviewDraft.Part?

        init(_ draft: ReviewDraft = ReviewComposerTests.draft, fields: [Field]) {
            self.fields = fields
            _draft = State(initialValue: draft)
        }

        var body: some View {
            ReviewComposer(draft: $draft, fields: fields, focus: $focus)
        }
    }

    static let draft = ReviewDraft(
        rating: 4,
        title: "Fits well",
        text: "True to size, and the colour is as shown.",
        photos: [PhotoSlotGrid.Photo(id: "one", image: ImageReference(id: "one"))]
    )

    static let words = ["Hated it", "Didn't like it", "It was fine", "Liked it", "Loved it"].map { Text(verbatim: $0) }
    static let missing = ValidationMessage(String("Choose a rating"), reason: .missing)

    /// One field of each part, in the app's words.
    static func everyPart(ratingError: ValidationMessage? = nil) -> [Field] {
        [
            .rating(Text(verbatim: "Overall rating"), labels: words, isRequired: true, error: ratingError),
            .title(Text(verbatim: "Title"), limit: 60),
            .text(
                Text(verbatim: "Your review"),
                help: Text(verbatim: "What did you like or dislike?"),
                limit: 500,
                isRequired: true
            ),
            .photos(Text(verbatim: "Photos"), maximum: 4, onAdd: {}, onRetry: { _ in })
        ]
    }

    @Test("A new draft has no rating, no words and no photos")
    func emptyDraft() {
        let draft = ReviewDraft()
        #expect(draft.rating == 0)
        #expect(draft.title.isEmpty)
        #expect(draft.text.isEmpty)
        #expect(draft.photos.isEmpty)
    }

    @Test("The title and the review's words read and write their own part of the draft; the rest aren't typed")
    func typedParts() {
        #expect(ReviewComposerLook.text(of: .title, in: Self.draft) == "Fits well")
        #expect(ReviewComposerLook.text(of: .text, in: Self.draft) == "True to size, and the colour is as shown.")
        #expect(ReviewComposerLook.text(of: .rating, in: Self.draft) == nil)
        #expect(ReviewComposerLook.text(of: .photos, in: Self.draft) == nil)
        var titled = Self.draft
        titled.title = "Runs small"
        #expect(ReviewComposerLook.setting(.title, to: "Runs small", in: Self.draft) == titled)
        var worded = Self.draft
        worded.text = "Order a size up."
        #expect(ReviewComposerLook.setting(.text, to: "Order a size up.", in: Self.draft) == worded)
        #expect(ReviewComposerLook.setting(.rating, to: "5", in: Self.draft) == Self.draft, "not typed")
    }

    @Test("A part listed twice is drawn once, where it first comes")
    func partsOnce() {
        let fields = FormParts.unique([
            .title(Text(verbatim: "Title")),
            .rating(Text(verbatim: "Rating")),
            .title(Text(verbatim: "Headline"))
        ] as [Field])
        #expect(fields.map(\.part) == [.title, .rating])
        #expect(fields.first?.label == Text(verbatim: "Title"))
    }

    @Test("Its events: shown with how many parts, a problem by its part and reason, an edit by its part")
    func events() {
        let log = ComponentLog()
        let events = FormPartEvents(log: log.log, category: ReviewComposerEvents.category)
        events.shown(partCount: 4)
        events.validationFailed(part: ReviewComposerLook.logName(of: .rating), reason: .missing)
        events.edited(part: ReviewComposerLook.logName(of: .text))
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "shown parts=4"),
            LogCoverageTests.Written(.warning, "validationFailed part=rating reason=missing"),
            LogCoverageTests.Written(.debug, "edited part=text")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.review-composer" })
    }

    @Test("Each part's name in the log is spelled out, never the app's words")
    func logNames() {
        #expect(ReviewComposerLook.logName(of: .rating) == "rating")
        #expect(ReviewComposerLook.logName(of: .title) == "title")
        #expect(ReviewComposerLook.logName(of: .text) == "text")
        #expect(ReviewComposerLook.logName(of: .photos) == "photos")
    }

    @Test("Drawn, it writes that it shows, each part in error, and each change of rating, never the review's words")
    func drawnLogs() {
        let log = ComponentLog()
        let appText = LogCoverageTests.appText
        let draft = ReviewDraft(rating: 0, title: appText, text: appText)
        let stage = Stage(Host(draft, fields: Self.everyPart(ratingError: Self.missing)).frame(width: 360).log(log.log))
        stage.show(Host(ReviewDraft(rating: 0, title: appText, text: appText), fields: Self.everyPart())
            .frame(width: 360)
            .log(log.log))
        let own = log.sink.entries.filter { $0.category == ReviewComposerEvents.category }
        #expect(own.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "shown parts=4"),
            LogCoverageTests.Written(.warning, "validationFailed part=rating reason=missing")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(appText) })
    }

    @Test("A change of rating counts as an edit of the rating, written once it's made")
    func ratingEdits() {
        #expect(ReviewComposerLook.editedPart(ratingFrom: 0, to: 3) == .rating)
        #expect(ReviewComposerLook.editedPart(ratingFrom: 3, to: 3) == nil)
    }

    @Test("VoiceOver reads the rating by its label with the app's word, the words by labels, the photos as a group")
    func read() {
        let applied = AppliedAccessibilityReading.values(
            in: Host(fields: Self.everyPart(ratingError: Self.missing)).frame(width: 360)
        )
        #expect(applied.contains(RatingPickerLook.accessibility(
            title: .given(Text(verbatim: "Overall rating")),
            rating: 4,
            maximum: 5,
            word: Text(verbatim: "Liked it")
        )))
        #expect(applied.contains(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Your review"),
            isRequired: true,
            error: nil
        )))
        let title = FormFieldLook.inputAccessibility(label: Text(verbatim: "Title"), isRequired: false, error: nil)
        #expect(applied.contains(title))
        let photos = LabelledInputLook.groupAccessibility(
            label: Text(verbatim: "Photos"),
            isRequired: false,
            error: nil
        )
        #expect(applied.contains(photos))
    }

    @Test("A required rating with an error reads its label, required, and the error as its hint; its value unchanged")
    func requiredRatingRead() throws {
        let applied = AppliedAccessibilityReading.values(
            in: Host(fields: Self.everyPart(ratingError: Self.missing)).frame(width: 360)
        )
        let named = FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Overall rating"),
            isRequired: true,
            error: Self.missing
        )
        let rating = RatingPickerLook.accessibility(
            title: .given(Text(verbatim: "Overall rating")),
            rating: 4,
            maximum: 5,
            word: Text(verbatim: "Liked it")
        )
        // The name goes on the stars themselves: applied right around the picker's own, inner views first.
        let stars = try #require(applied.firstIndex(of: rating))
        #expect(applied.indices.contains(stars + 1) && applied[stars + 1] == named)
        let words = AccessibilityWords(named)
        #expect(words.label == "Overall rating, required")
        #expect(words.hint == "Choose a rating")
        #expect(words.value == nil, "the stars keep their own value")
        #expect(AccessibilityWords(rating).value == "4 of 5, Liked it")
    }

    @Test(
        "Each label starts at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let titled = Host(fields: [.title(ComponentDirection.probe(ComponentDirection.red))]).frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: titled,
            family: family,
            direction: direction
        )
        let rated = Host(fields: [.rating(ComponentDirection.probe(ComponentDirection.blue))]).frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.blue,
            isLeading: true,
            in: rated,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Every part draws inside a narrow phone, at the largest text size too",
        arguments: ScriptRenderingTests.textSizes
    )
    func largestText(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Host(fields: Self.everyPart(ratingError: Self.missing)),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A label in each script shows whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // Drawn empty, as the form field's own test draws it: the label is what's checked, not what's typed.
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            Host(ReviewDraft(), fields: [.text(label)])
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            Host(fields: [.rating(label)])
        }
    }
}
