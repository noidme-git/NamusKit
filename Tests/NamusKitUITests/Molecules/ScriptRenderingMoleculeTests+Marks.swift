import SwiftUI
import Testing
@testable import NamusKitUI

/// The molecules that mark or cover something with words, a verification badge's caption, a swipe stamp, a watermark,
/// a checkbox's label, the solid and floating buttons' labels and the cover over hidden content, drawn in Hindi, Tamil
/// and Telugu at the default text size and the largest: their words show whole, wrapped, or shrunk where that's how
/// the part fits them, over nothing but their own background, and what they draw stays inside their frame; where words
/// sit beside a mark, they sit after it on the line, and under it at the leading edge at accessibility sizes. See
/// ``ScriptRenderingTests`` for the checks the script tests share.
///
/// Each part is drawn as an app shows it, with no room added around it, so words that meet its edges are held to its
/// own frame.
extension ScriptRenderingMoleculeTests {
    @Test(
        "A verification badge's words, the kit's own for each kind in the script's language, stay whole inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func verificationBadgeWords(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let locale = try #require(BuiltStrings.languages[sample.language])
        let width = ScriptRenderingTests.labelWidth
        for kind in VerificationBadgeTests.builtInKinds {
            let badge = VerificationBadge(kind, showsCaption: true)
            let line = try ScriptDrawing.draw(badge, textSize: textSize, locale: locale)
            let narrow = try ScriptDrawing.draw(badge, textSize: textSize, locale: locale, width: width)
            #expect(line.pixels.isVisible(inside: line.frame), "\(kind): draws")
            #expect(
                ScriptDrawing.keepsInk(narrow.pixels.ink, of: line.pixels.ink),
                "\(kind): cut short at \(width) points"
            )
            try Self.withBadgeRoomAwaited {
                #expect(!line.overflows, "drawn outside the view: \(kind)")
                #expect(!narrow.overflows, "drawn outside the view at \(width) points: \(kind)")
            }
        }
    }

    @Test(
        "A badge's words for an app's own kind show whole beside its mark, wrapped in a narrow space, over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func verificationBadgeTitle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let width = ScriptRenderingTests.labelWidth
        try Self.withBadgeRoomAwaited {
            try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: width) { title in
                let kind = VerificationKind.custom(id: "background", title: title, systemImage: "checkmark.seal.fill")
                return VerificationBadge(kind, showsCaption: true)
            }
        }
    }

    @Test(
        "A badge's words sit after its mark on the line, and under it at the leading edge at accessibility sizes",
        arguments: ScriptRenderingTests.textSizes, ComponentDirection.directions
    )
    func verificationBadgeStacks(textSize: DynamicTypeSize, direction: LayoutDirection) throws {
        let palette = Theme.solid.palette(for: .light)
        for sample in ScriptSample.all {
            let badge = VerificationBadge(.photo, showsCaption: true)
                .environment(\.dynamicTypeSize, textSize)
                .environment(\.locale, try #require(BuiltStrings.languages[sample.language]))
            // The mark is drawn in the accent, the words in the secondary text colour.
            let placement = try PartPlacement.of(
                palette.secondaryText,
                against: palette.accent.text,
                in: try ComponentDirection.draw(badge, in: .solid, direction: direction),
                direction: direction,
                tolerance: PartPlacement.scriptTextTolerance
            )
            let expected = textSize.isAccessibilitySize ? PartPlacement.below(.leading) : .after
            #expect(placement == expected, "\(sample.language), \(direction): \(placement)")
        }
    }

    /// The badge's known issue holds only while its words are drawn past its frame: this fails once they aren't, so
    /// the known issue comes out with the fix.
    @Test(
        "Until a badge keeps room around its words, its Telugu words are drawn past its frame",
        .enabled(if: ScriptRenderingMoleculeTests.badgeAwaitsMerge, "The badge's words are held to its frame")
    )
    func badgeWaitsForItsRoom() throws {
        let kind = VerificationKind.custom(
            id: "identity",
            title: Text(verbatim: Self.teluguBelowTheLine),
            systemImage: "checkmark.seal.fill"
        )
        let drawn = try ScriptDrawing.draw(VerificationBadge(kind, showsCaption: true), textSize: .large)
        #expect(drawn.overflows, "The badge keeps room around its words now: set badgeAwaitsMerge to false")
    }

    /// Whether the verification badge waits for the organisms merge to keep room around its caption: its file changes
    /// on both organisms branches, so it can't change here until they merge. Until then, the marks Tamil and Telugu
    /// draw above and below a line, and Devanagari's at its leading edge, are drawn past the badge's frame, and so is
    /// the phone kind's symbol, which reaches past its own frame in every language; ``badgeWaitsForItsRoom()`` shows
    /// the words still are. Once the badge keeps its room, set this false, so its tests hold it to its frame.
    nonisolated static let badgeAwaitsMerge = true

    /// Telugu words with a vowel sign that reaches well below the line: "identity verified", as the kit's catalogue
    /// writes it, given as they are so the drawing doesn't rest on a compiled catalogue.
    static let teluguBelowTheLine = "గుర్తింపు ధృవీకరించబడింది"

    /// Runs `checks`, a verification badge's checks, with their "drawn outside the view" issues known while
    /// ``badgeAwaitsMerge``: issues that may not occur, as for Hindi's words at the default text size, which a badge's
    /// symbol is taller than.
    private static func withBadgeRoomAwaited(_ checks: () throws -> Void) throws {
        try withKnownIssue("Its words take their room after the organisms merge", isIntermittent: true) {
            try checks()
        } when: {
            badgeAwaitsMerge
        } matching: { issue in
            issue.comments.contains { $0.rawValue.hasPrefix("drawn outside the view") }
        }
    }

    /// A stamp's word takes one line and shrinks, to half its size, to fit a card narrower than it, so a long word
    /// shows whole: in three quarters of its own width it has to shrink, and less than half as much as it may.
    @Test(
        "A swipe stamp's word shows whole inside its outline, at its own width and shrunk on a card narrower than it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func swipeStamp(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        func stamp(_ word: Text) -> SwipeStamp {
            SwipeStamp(word, tone: .success, progress: 1)
        }
        try ScriptRenderingTests.checkTitle(sample.label, textSize: textSize) { stamp($0) }
        let line = try ScriptDrawing.draw(stamp(Text(verbatim: sample.label)), textSize: textSize)
        let width = CGFloat(line.frame.width / ScriptDrawing.scale) * 3 / 4
        func drawn(_ word: String) throws -> ScriptDrawing.Drawn {
            try ScriptDrawing.draw(stamp(Text(verbatim: word)), textSize: textSize, width: width)
        }
        let narrow = try drawn(sample.label)
        #expect(!narrow.overflows, "drawn outside the stamp at \(width) points")
        // Cut short, the word and the word with more after it end alike, in an ellipsis; shrunk, they differ.
        #expect(ScriptDrawing.differ(narrow, try drawn(sample.label + "W")), "cut short at \(width) points")
    }

    @Test(
        "A watermark's words, tiled across a view, draw inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func watermark(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        for words in [sample.label, sample.title] {
            // A clear view, so all that's drawn is the mark.
            let picture = Color.clear.frame(width: Self.photo.width, height: Self.photo.height)
            let drawn = try ScriptDrawing.draw(picture.watermark(Text(verbatim: words)), textSize: textSize)
            #expect(drawn.pixels.isVisible(inside: drawn.frame), "the words draw: \(words)")
            #expect(!drawn.overflows, "drawn outside the view: \(words)")
        }
    }

    /// The size of the photo the overlays are drawn over, in points: as wide as a narrow phone shows a photo in a
    /// card, and less tall.
    static let photo = CGSize(width: 320, height: 240)

    @Test(
        "A checkbox's label shows whole beside its mark, wrapped on a narrow phone, over neither, on and off",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func selectionMarkToggle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        for isOn in [false, true] {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
                Toggle(isOn: .constant(isOn)) { label }
                    .toggleStyle(.selectionMark)
            }
        }
    }

    @Test(
        "A checkbox's label sits after its mark on the line, and under it at the leading edge at accessibility sizes",
        arguments: ScriptRenderingTests.textSizes, ComponentDirection.directions
    )
    func selectionMarkToggleStacks(textSize: DynamicTypeSize, direction: LayoutDirection) throws {
        let palette = Theme.solid.palette(for: .light)
        for sample in ScriptSample.all {
            let toggle = Toggle(isOn: .constant(true)) { Text(verbatim: sample.title) }
                .toggleStyle(.selectionMark)
                .environment(\.dynamicTypeSize, textSize)
            // On, the mark is drawn in the accent; the label is in the primary text colour.
            let placement = try PartPlacement.of(
                palette.primaryText,
                against: palette.accent.text,
                in: try ComponentDirection.draw(toggle, in: .solid, direction: direction),
                direction: direction,
                tolerance: PartPlacement.scriptTextTolerance
            )
            let expected = textSize.isAccessibilitySize ? PartPlacement.below(.leading) : .after
            #expect(placement == expected, "\(sample.language), \(direction): \(placement)")
        }
    }

    @Test(
        "A primary, secondary and floating button's label shows whole on it, and wraps whole in a narrow space",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func buttonLabels(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try Self.checkButtonLabel(.primary, sample: sample, textSize: textSize)
        try Self.checkButtonLabel(.secondary, sample: sample, textSize: textSize)
        try Self.checkButtonLabel(.floating, sample: sample, textSize: textSize)
    }

    /// Checks `sample`'s label whole on a button in `style`, at its own width; and its title, several words, at its
    /// own width and wrapped in a label's narrow space.
    private static func checkButtonLabel(
        _ style: some ButtonStyle,
        sample: ScriptSample,
        textSize: DynamicTypeSize
    ) throws {
        try ScriptRenderingTests.checkTitle(sample.label, textSize: textSize) { label in
            Button {} label: { label }
                .buttonStyle(style)
        }
        let width = ScriptRenderingTests.labelWidth
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: width) { label in
            Button {} label: { label }
                .buttonStyle(style)
        }
    }

    /// The cover picks the largest of its three forms the hidden view is tall enough for: the lock and the label, the
    /// lock alone on its panel, or the lock by itself.
    @Test(
        "A hidden view's cover shows its label whole on its panel, wrapped to the view's width, or the lock alone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func concealedCover(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let picture = Rectangle().fill(Color(ComponentDirection.blue))
        let wide = try Self.coverLabelInk(sample.title, textSize: textSize) {
            picture.frame(width: Self.photo.width, height: Self.photo.height).concealed(true, label: $0)
        }
        #expect(wide.count > 0, "the label shows")
        #expect(wide.overlapping <= ScriptDrawing.noticeableDifference, "the label draws over the lock or its panel")
        let width = ScriptRenderingTests.labelWidth
        let narrow = try Self.coverLabelInk(sample.title, textSize: textSize) {
            picture.frame(width: width, height: Self.photo.height).concealed(true, label: $0)
        }
        #expect(ScriptDrawing.keepsInk(narrow.count, of: wide.count), "the label is cut short at \(width) points")
        #expect(narrow.overlapping <= ScriptDrawing.noticeableDifference, "the label draws over the lock or its panel")
        // A line of text is too short for the label: the lock shows alone, and none of the label.
        let line = try Self.coverLabelInk(sample.title, textSize: textSize) {
            Text(verbatim: sample.label).concealed(true, label: $0)
        }
        #expect(line.count == 0, "the label shows over a line of text")
    }

    /// What the label of the cover `make` puts over a hidden view draws: its pixels, and how many of them fall on
    /// something else, as ``ScriptDrawing/titlePixels(shown:hidden:)`` counts them. Checks that nothing is drawn
    /// outside the view.
    private static func coverLabelInk(
        _ label: String,
        textSize: DynamicTypeSize,
        sourceLocation: SourceLocation = #_sourceLocation,
        make: (Text) -> some View
    ) throws -> (count: Int, overlapping: Int) {
        let shown = try ScriptDrawing.draw(make(Text(verbatim: label)), textSize: textSize)
        #expect(!shown.overflows, "drawn outside the view", sourceLocation: sourceLocation)
        let clear = Text(verbatim: label).foregroundStyle(Color.clear)
        let hidden = try ScriptDrawing.draw(make(clear), textSize: textSize)
        return ScriptDrawing.titlePixels(shown: shown, hidden: hidden)
    }
}
