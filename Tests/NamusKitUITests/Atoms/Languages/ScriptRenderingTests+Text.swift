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
}

extension ScriptSample {
    /// The sample's language with Latin digits: what ``nativeDigits`` writes, but for the digits, so a view drawn in
    /// each differs only where it writes a number as the locale does.
    var latinDigits: Locale {
        Locale(identifier: "\(language)_IN@numbers=latn")
    }
}
