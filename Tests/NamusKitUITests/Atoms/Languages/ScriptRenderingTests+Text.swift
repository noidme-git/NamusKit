import SwiftUI
import Testing
@testable import NamusKitUI

/// The text atoms that write numbers and words, drawn in Hindi, Tamil and Telugu, and with the digits those languages
/// write in, at the default text size and the largest: their numbers are drawn in the script's own digits, never in
/// Latin digits a formatter fixed, their words show whole, and what they draw stays inside their frame. See
/// ``ScriptRenderingTests`` for the checks the script tests share.
///
/// Each of them is a bare text, whose frame is its lines' box, and the marks these scripts draw above and below the
/// line reach past that box, as they do from any text. So each is drawn inside the room the kit's views keep where
/// words meet their edges (``TextMarkRoom``), and held to that frame, as it is in every view that holds it.
extension ScriptRenderingTests {
    @Test("The digit check finds Latin digits written whatever the locale, and passes digits the locale writes")
    func nativeDigitsCheck() throws {
        let sample = ScriptSample.hindi
        func differs(_ view: some View) throws -> Bool {
            let native = try ScriptDrawing.draw(view.textMarkRoom(), textSize: .large, locale: sample.nativeDigits)
            let latin = try ScriptDrawing.draw(view.textMarkRoom(), textSize: .large, locale: sample.latinDigits)
            return ScriptDrawing.differ(native, latin)
        }
        // Written ahead of time with a locale of its own, as a formatter that fixes Latin digits writes it.
        #expect(try !differs(Text(verbatim: 1_204.formatted(.number.locale(Self.latinDigits)))))
        #expect(try differs(Text(1_204, format: .number)))
    }

    /// A running time draws the second it's drawn in, so two drawings a moment apart can show two seconds and differ
    /// whatever digits they're in: the check passes only where the drawings in Latin digits on either side of the
    /// native one match.
    @Test("The counting digit check finds a running time fixed to Latin digits, and passes one in the locale's digits")
    func countingDigitsCheck() throws {
        let sample = ScriptSample.hindi
        let running = Text(timerInterval: Date.now.addingTimeInterval(-3_725)...Date.distantFuture, countsDown: false)
        #expect(try TextScripts.drawsNativeDigitsWhileCounting(running, sample: sample, textSize: .large) == true)
        // Counted in a locale of its own, as a view that ignores the reader's locale counts it.
        let fixed = running.environment(\.locale, Self.latinDigits)
        #expect(try TextScripts.drawsNativeDigitsWhileCounting(fixed, sample: sample, textSize: .large) == false)
    }

    @Test("The whole-words check finds words cut short to an ellipsis in a narrow space, and passes words that wrap")
    func wholeWordsCheck() throws {
        let words = Text(verbatim: ScriptSample.telugu.title)
        let wrapped = try TextScripts.drawnWrapped(words, textSize: .large, locale: Self.latinDigits)
        #expect(TextScripts.keepsInk(of: wrapped.line, in: wrapped.narrow))
        let cut = try TextScripts.drawnWrapped(words.lineLimit(1), textSize: .large, locale: Self.latinDigits)
        #expect(!TextScripts.keepsInk(of: cut.line, in: cut.narrow))
    }

    @Test(
        "A count is drawn in the script's own digits, exact and short, alone and with its noun",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func countText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let counts: [(String, CountText)] = [
            ("exact", CountText(1_204)),
            ("short", CountText(1_204, notation: .compact)),
            ("short, in parentheses", CountText(1_250_000, notation: .compact, isParenthesized: true)),
            ("with its noun", CountText(1_207) { _ in Text(verbatim: sample.label) })
        ]
        for (name, count) in counts {
            try TextScripts.expectNativeDigits(count, sample: sample, textSize: textSize, name)
        }
    }

    /// 4 December 2020 at 17:07 UTC: a date long past, so a day is written as its full date whenever the test runs.
    static let longAgo = Date(timeIntervalSince1970: 1_607_101_620)

    @Test(
        "A time and a day are drawn in the script's own digits, and today in the language's own word",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func timestampText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        for style in [TimestampText.Style.time, .day] {
            let stamp = TimestampText(Self.longAgo, style: style)
                .environment(\.timeZone, .gmt)
                .environment(\.calendar, Calendar(identifier: .gregorian))
            try TextScripts.expectNativeDigits(stamp, sample: sample, textSize: textSize, "\(style)")
        }
        // Today has no digits: whatever day the test runs on, the style names it in a word.
        let today = TimestampText(.now, style: .day)
        try TextScripts.expectInside(today, textSize: textSize, locale: sample.nativeDigits, "today")
    }

    @Test(
        "A length of time is drawn in the script's own digits, in minutes and seconds and with hours",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func durationText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let lengths: [(String, Duration)] = [("m:ss", .seconds(42)), ("h:mm:ss", .seconds(3_660))]
        for (name, length) in lengths {
            try TextScripts.expectNativeDigits(DurationText(length), sample: sample, textSize: textSize, name)
        }
    }

    @Test(
        "A running time, which the system counts as it draws it, is drawn in the script's own digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func runningDurationText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // Started an hour, two minutes and five seconds ago: "1:02:05", and counting.
        let running = DurationText(since: .now.addingTimeInterval(-3_725))
        try TextScripts.expectNativeDigitsWhileCounting(running, sample: sample, textSize: textSize, "running")
    }

    @Test(
        "A distance and its unit are drawn in the script and its own digits, under the floor and in whole kilometres",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func distanceText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let floor = Measurement(value: 1, unit: UnitLength.kilometers)
        let distances: [(String, Measurement<UnitLength>)] = [
            ("metres, under the floor", Measurement(value: 800, unit: .meters)),
            ("kilometres", Measurement(value: 12.4, unit: .kilometers))
        ]
        for (name, distance) in distances {
            try TextScripts.expectNativeDigits(DistanceText(distance), sample: sample, textSize: textSize, name)
            // The unit's words come from the reader's locale, so they're the language's own, not "km".
            let shown = try #require(ShownDistance(distance, floor: floor, locale: sample.nativeDigits))
            let unit = shown.measurement.formatted(DistanceFormat.style(.abbreviated, locale: sample.nativeDigits))
            #expect(!unit.contains { $0.isASCII && $0.isLetter }, "\(name): \(unit) is written in the script")
        }
    }

    @Test(
        "A stock running low has its count in the script's own digits, and its words stay whole in a narrow space",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func stockStatusText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let low = StockStatusText(.limited(remaining: 3))
        try TextScripts.expectNativeDigits(low, sample: sample, textSize: textSize, "only 3 left")
        try TextScripts.expectWhole(low, textSize: textSize, locale: sample.nativeDigits, "only 3 left")
    }

    /// A match counted in characters that ends after a cluster's first one, or starts at its last, would draw one shape
    /// in two weights: the cluster comes apart into the letters and visible viramas it's made of.
    @Test(
        "A match that starts or ends inside a cluster its script draws as one draws the whole cluster in bold",
        arguments: ClusterSample.all, ScriptRenderingTests.textSizes
    )
    func matchHighlightClusters(sample: ClusterSample, textSize: DynamicTypeSize) throws {
        let locale = Locale(identifier: sample.language)
        func drawn(_ highlights: [Range<Int>]) throws -> ScriptDrawing.Drawn {
            let text = MatchHighlightText(sample.words, highlights: highlights)
            return try TextScripts.expectInside(text, textSize: textSize, locale: locale, "\(highlights)")
        }
        let cluster = sample.cluster.count
        let words = sample.words.count
        let whole = try drawn([0..<cluster])
        #expect(ScriptDrawing.differ(whole, try drawn([])), "the match draws in bold")
        #expect(!ScriptDrawing.differ(try drawn([0..<1]), whole), "a match that ends inside the cluster")
        let fromInside = try drawn([cluster - 1..<words])
        #expect(!ScriptDrawing.differ(fromInside, try drawn([0..<words])), "a match that starts inside the cluster")
    }

    @Test(
        "Text with a match wraps inside a narrow phone in each script",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func matchHighlightText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let text = MatchHighlightText(sample.title, highlights: [0..<3, 9..<14])
        let width = Self.narrowWidth
        try TextScripts.expectInside(text, textSize: textSize, locale: sample.nativeDigits, width: width, "title")
    }
}

/// Words that start with a cluster of consonants their script joins with a virama and draws as one shape.
struct ClusterSample: CustomTestStringConvertible, Sendable {
    /// The language, as the kit's catalogue names it.
    let language: String
    /// The words.
    let words: String
    /// The cluster they start with.
    let cluster: String

    var testDescription: String { language }

    /// Hindi's "क्ष", Tamil's "க்ஷ" and Telugu's "క్ష", each starting a word, with the vowel sign on it: "excuse me",
    /// "well-being" and "sorry". Swift counts Hindi's and Telugu's as one character, and Tamil's as two.
    static let all = [
        ClusterSample(language: "hi", words: "क्षमा करें", cluster: "क्ष"),
        ClusterSample(language: "ta", words: "க்ஷேமம்", cluster: "க்ஷே"),
        ClusterSample(language: "te", words: "క్షమించండి", cluster: "క్ష")
    ]
}

/// How the script tests check a text atom: drawn inside the room the kit's views keep around words, in a sample's
/// language with the script's own digits, and again with Latin digits.
@MainActor
enum TextScripts {
    /// Checks that `view`, drawn inside the room the kit's views keep around words, at `textSize` in `locale`, `width`
    /// points wide or at its ideal width, draws something and keeps it inside that frame; `name` says which drawing
    /// failed.
    @discardableResult
    static func expectInside(
        _ view: some View,
        textSize: DynamicTypeSize,
        locale: Locale,
        width: CGFloat? = nil,
        _ name: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> ScriptDrawing.Drawn {
        let drawn = try ScriptDrawing.draw(view.textMarkRoom(), textSize: textSize, locale: locale, width: width)
        #expect(drawn.pixels.isVisible(inside: drawn.frame), "\(name): draws", sourceLocation: sourceLocation)
        #expect(!drawn.overflows, "\(name): drawn outside its frame", sourceLocation: sourceLocation)
        return drawn
    }

    /// Checks, as ``expectInside(_:textSize:locale:width:_:sourceLocation:)`` does, that `view` keeps inside its frame
    /// in `sample`'s language with the script's own digits, and that its numbers are drawn in those digits: drawn in
    /// the same language with Latin digits, which changes nothing else, it looks different.
    static func expectNativeDigits(
        _ view: some View,
        sample: ScriptSample,
        textSize: DynamicTypeSize,
        width: CGFloat? = nil,
        _ name: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let native = try expectInside(
            view,
            textSize: textSize,
            locale: sample.nativeDigits,
            width: width,
            name,
            sourceLocation: sourceLocation
        )
        let latin = try ScriptDrawing.draw(
            view.textMarkRoom(),
            textSize: textSize,
            locale: sample.latinDigits,
            width: width
        )
        #expect(
            ScriptDrawing.differ(native, latin),
            "\(name): drawn in the script's digits",
            sourceLocation: sourceLocation
        )
    }

    /// How many times a check of digits the system counts draws its three drawings again, where a second turns
    /// during them. A try takes a small part of a second, so a second turns during every try only on a machine that
    /// draws three views more slowly than a second.
    nonisolated static let countingTries = 10

    /// Whether `view`, whose digits the system counts as it draws them, such as a running time's, draws them in
    /// `sample`'s own digits: drawn in the same language with Latin digits, just before and just after, it looks
    /// different. A time that counts one way never shows a second twice, so where the two drawings in Latin digits
    /// look alike, all three show the same second; where they don't, the three are drawn again, up to
    /// ``countingTries`` times. Nil where a second turned during every try.
    static func drawsNativeDigitsWhileCounting(
        _ view: some View,
        sample: ScriptSample,
        textSize: DynamicTypeSize
    ) throws -> Bool? {
        func drawn(_ locale: Locale) throws -> ScriptDrawing.Drawn {
            try ScriptDrawing.draw(view.textMarkRoom(), textSize: textSize, locale: locale)
        }
        for _ in 0..<countingTries {
            let before = try drawn(sample.latinDigits)
            let native = try drawn(sample.nativeDigits)
            let after = try drawn(sample.latinDigits)
            if !ScriptDrawing.differ(before, after) {
                return ScriptDrawing.differ(native, before)
            }
        }
        return nil
    }

    /// Checks, as ``expectNativeDigits(_:sample:textSize:width:_:sourceLocation:)`` does, a view whose digits the
    /// system counts as it draws them, such as a running time: it keeps inside its frame in `sample`'s language with
    /// the script's own digits, and draws its digits in them (``drawsNativeDigitsWhileCounting(_:sample:textSize:)``).
    static func expectNativeDigitsWhileCounting(
        _ view: some View,
        sample: ScriptSample,
        textSize: DynamicTypeSize,
        _ name: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        try expectInside(view, textSize: textSize, locale: sample.nativeDigits, name, sourceLocation: sourceLocation)
        let answer = try drawsNativeDigitsWhileCounting(view, sample: sample, textSize: textSize)
        let isNative = try #require(
            answer as Bool?,
            "\(name): a second turned during every try",
            sourceLocation: sourceLocation
        )
        #expect(isNative, "\(name): drawn in the script's digits", sourceLocation: sourceLocation)
    }

    /// A view's words drawn on one line, and wrapped in a space half as wide.
    struct Wrapped {
        /// The words on one line, at their ideal width.
        let line: ScriptDrawing.Drawn
        /// The words in a space half as wide, where they must wrap.
        let narrow: ScriptDrawing.Drawn
        /// How wide that space is, in points.
        let width: CGFloat
    }

    /// `view` drawn inside the room the kit's views keep around words, at `textSize` in `locale`: on one line at its
    /// ideal width, and in a space half as wide, where its words must wrap.
    static func drawnWrapped(_ view: some View, textSize: DynamicTypeSize, locale: Locale) throws -> Wrapped {
        let line = try ScriptDrawing.draw(view.textMarkRoom(), textSize: textSize, locale: locale)
        let width = CGFloat(line.frame.width / ScriptDrawing.scale / 2)
        let narrow = try ScriptDrawing.draw(view.textMarkRoom(), textSize: textSize, locale: locale, width: width)
        return Wrapped(line: line, narrow: narrow, width: width)
    }

    /// Whether the words drawn in `narrow` keep all but the anti-aliasing of their ink drawn on one `line`: wrapped,
    /// they draw the same glyphs, and cut short to an ellipsis, they lose some.
    static func keepsInk(of line: ScriptDrawing.Drawn, in narrow: ScriptDrawing.Drawn) -> Bool {
        Double(narrow.pixels.ink) >= Double(line.pixels.ink) * 0.97
    }

    /// Checks that `view`'s words show whole in a space half as wide as they take on one line: they wrap there, keep
    /// their ink, and stay inside the frame.
    static func expectWhole(
        _ view: some View,
        textSize: DynamicTypeSize,
        locale: Locale,
        _ name: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let drawn = try drawnWrapped(view, textSize: textSize, locale: locale)
        let narrow = drawn.narrow
        #expect(narrow.pixels.isVisible(inside: narrow.frame), "\(name): draws", sourceLocation: sourceLocation)
        #expect(!narrow.overflows, "\(name): drawn outside its frame", sourceLocation: sourceLocation)
        #expect(
            narrow.frame.height > drawn.line.frame.height,
            "\(name): wraps in \(drawn.width) points",
            sourceLocation: sourceLocation
        )
        #expect(
            keepsInk(of: drawn.line, in: narrow),
            "\(name): cut short in \(drawn.width) points",
            sourceLocation: sourceLocation
        )
    }
}

extension ScriptSample {
    /// The sample's language with Latin digits: what ``nativeDigits`` writes, but for the digits, so a view drawn in
    /// each differs only where it writes a number as the locale does.
    var latinDigits: Locale {
        Locale(identifier: "\(language)_IN@numbers=latn")
    }
}
