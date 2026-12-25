import NamusKitUITesting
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
    /// A label's narrow space holds every kind's words on one line at the default text size, so each badge is drawn
    /// in half its own width too, where its words must wrap. The badge kept no room around its words, so Tamil's and
    /// Telugu's marks above and below the line, and Devanagari's at its leading edge where the words stack under the
    /// symbol, were drawn past its frame, as was the phone kind's symbol in every language.
    @Test(
        "A verification badge's words, the kit's own for each kind in the script's language, stay whole inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func verificationBadgeWords(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let locale = try #require(BuiltStrings.languages[sample.language])
        for kind in VerificationBadgeTests.builtInKinds {
            let badge = VerificationBadge(kind, showsCaption: true)
            let drawn = try ComponentScripts.expectWhole(badge, textSize: textSize, locale: locale, "\(kind)")
            #expect(!drawn.line.overflows, "\(kind): drawn outside its frame on one line: \(drawn.line.reach)")
        }
    }

    /// With no room around its words, Tamil's and Telugu's marks below the line were drawn past the badge's frame.
    @Test(
        "A badge's words for an app's own kind show whole beside its mark, wrapped in a narrow space, over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func verificationBadgeTitle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let width = ScriptRenderingTests.labelWidth
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: width) { title in
            let kind = VerificationKind.custom(id: "background", title: title, systemImage: "checkmark.seal.fill")
            return VerificationBadge(kind, showsCaption: true)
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
                tolerance: PartPlacement.scriptTextTolerance(at: textSize)
            )
            let expected = textSize.isAccessibilitySize ? PartPlacement.below(.leading) : .after
            #expect(placement == expected, "\(sample.language), \(direction): \(placement)")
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
        #expect(narrow.frame.height <= line.frame.height, "wrapped at \(width) points")
        #expect(!narrow.overflows, "drawn outside the stamp at \(width) points: \(narrow.reach)")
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
            #expect(!drawn.overflows, "drawn outside the view: \(words): \(drawn.reach)")
        }
    }

    /// The size of the photo the overlays are drawn over, in points: as wide as a narrow phone shows a photo in a
    /// card, and less tall.
    static let photo = CGSize(width: 320, height: 240)

    /// A word alone shows a side bearing at the row's leading edge where the label stacks under the mark.
    @Test(
        "A checkbox's label, a word or a sentence, shows whole beside its mark, wrapped on a narrow phone, on and off",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func selectionMarkToggle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        for isOn in [false, true] {
            for words in [sample.title, sample.label] {
                try ComponentScripts.checkNarrowTitle(words, textSize: textSize) { label in
                    Toggle(isOn: .constant(isOn)) { label }
                        .toggleStyle(.selectionMark)
                }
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
                tolerance: PartPlacement.scriptTextTolerance(at: textSize)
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
        // Under the largest text the label is taller than a card's photo, where the lock shows alone, as it should: a
        // photo as large as a phone's screen holds it.
        let screen = CGSize(width: PhoneScreen.width, height: PhoneScreen.height)
        let photo = textSize.isAccessibilitySize ? screen : Self.photo
        let wide = try Self.coverLabelInk(sample.title, textSize: textSize) {
            picture.frame(width: photo.width, height: photo.height).concealed(true, label: $0)
        }
        #expect(wide.count > 0, "the label shows")
        #expect(wide.overlapping <= ScriptDrawing.noticeableDifference, "the label draws over the lock or its panel")
        let width = ScriptRenderingTests.labelWidth
        let narrow = try Self.coverLabelInk(sample.title, textSize: textSize) {
            picture.frame(width: width, height: photo.height).concealed(true, label: $0)
        }
        // Wrapped whole on its panel, or, too tall for the photo, not shown: the lock alone, never a label cut short.
        #expect(
            narrow.count == 0 || ScriptDrawing.keepsInk(narrow.ink, of: wide.ink),
            "the label is cut short at \(width) points"
        )
        #expect(narrow.overlapping <= ScriptDrawing.noticeableDifference, "the label draws over the lock or its panel")
        // A line of text is too short for the label: the lock shows alone, and none of the label.
        let line = try Self.coverLabelInk(sample.title, textSize: textSize) {
            Text(verbatim: sample.label).concealed(true, label: $0)
        }
        #expect(line.count == 0, "the label shows over a line of text")
    }

    /// What the label of the cover `make` puts over a hidden view draws: its pixels, how many of them fall on something
    /// else, and its ink, as ``ScriptDrawing/titlePixels(shown:hidden:)`` reads them. Checks that nothing is drawn
    /// outside the view.
    private static func coverLabelInk(
        _ label: String,
        textSize: DynamicTypeSize,
        sourceLocation: SourceLocation = #_sourceLocation,
        make: (Text) -> some View
    ) throws -> ScriptDrawing.TitleInk {
        let shown = try ScriptDrawing.draw(make(Text(verbatim: label)), textSize: textSize)
        #expect(!shown.overflows, "drawn outside the view: \(shown.reach)", sourceLocation: sourceLocation)
        let clear = Text(verbatim: label).foregroundStyle(Color.clear)
        let hidden = try ScriptDrawing.draw(make(clear), textSize: textSize)
        return ScriptDrawing.titlePixels(shown: shown, hidden: hidden)
    }
}
