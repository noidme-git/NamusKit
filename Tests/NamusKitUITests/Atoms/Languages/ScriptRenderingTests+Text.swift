import SwiftUI
import Testing
@testable import NamusKitUI

/// The text atoms that write numbers and words, drawn in Hindi, Tamil and Telugu, and with the digits those languages
/// write in, at the default text size and the largest: their numbers are drawn in the script's own digits, never in
/// Latin digits a formatter fixed, their words show whole, and what they draw stays inside their frame. See
/// ``ScriptRenderingTests`` for the sizes the script tests share, and ``ComponentScripts`` for their checks.
///
/// Each of them is a bare text, whose frame is its lines' box, and the marks these scripts draw above and below the
/// line reach past that box, as they do from any text. So each is drawn inside the room the kit's views keep where
/// words meet their edges (``TextMarkRoom``), and held to that frame, as the kit's views that hold it keep it.
extension ScriptRenderingTests {
    /// A locale of its own, as a formatter that writes Latin digits whatever the reader's locale is given.
    static let fixedLocale = Locale(identifier: "en_US_POSIX")

    @Test("The digit check finds Latin digits written whatever the locale, and passes digits the locale writes")
    func nativeDigitsCheck() throws {
        func isNative(_ text: Text) throws -> Bool {
            try ComponentScripts.drawsNativeDigits(text.textMarkRoom(), sample: .hindi, textSize: .large)
        }
        // Written ahead of time in a locale of its own, as a formatter that fixes Latin digits writes it.
        #expect(try !isNative(Text(verbatim: 1_204.formatted(.number.locale(Self.fixedLocale)))))
        #expect(try isNative(Text(1_204, format: .number)))
    }

    /// A running time draws the second it's drawn in, so two drawings a moment apart can show two seconds and differ
    /// whatever digits they're in: the check passes only where the drawings in Latin digits on either side of the
    /// native one match.
    @Test("The counting digit check finds a running time fixed to Latin digits, and passes one in the locale's digits")
    func countingDigitsCheck() throws {
        func isNative(_ view: some View) throws -> Bool? {
            try ComponentScripts.drawsNativeDigitsWhileCounting(view.textMarkRoom(), sample: .hindi, textSize: .large)
        }
        let running = Text(timerInterval: Date.now.addingTimeInterval(-3_725)...Date.distantFuture, countsDown: false)
        #expect(try isNative(running) == true)
        // Counted in a locale of its own, as a view that ignores the reader's locale counts it.
        #expect(try isNative(running.environment(\.locale, Self.fixedLocale)) == false)
    }

    @Test("The whole-words check finds words cut short to an ellipsis in a narrow space, and passes words that wrap")
    func wholeWordsCheck() throws {
        let sample = ScriptSample.telugu
        func keepsInk(_ words: some View) throws -> Bool {
            let locale = sample.nativeDigits
            let drawn = try ComponentScripts.drawnWrapped(words.textMarkRoom(), textSize: .large, locale: locale)
            return ScriptDrawing.keepsInk(drawn.narrow.pixels.ink, of: drawn.line.pixels.ink)
        }
        let words = Text(verbatim: sample.title)
        #expect(try keepsInk(words))
        #expect(try !keepsInk(words.lineLimit(1)))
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
            ("at least", CountText(1_000, notation: .atLeast)),
            ("with its noun", CountText(1_207) { _ in Text(verbatim: sample.label) })
        ]
        for (name, count) in counts {
            try ComponentScripts.expectNativeDigits(count.textMarkRoom(), sample: sample, textSize: textSize, name)
        }
    }

    /// 4 December 2020 at 17:07 UTC: a date long past, so a day is written as its full date whenever the test runs.
    static let longAgo = Date(timeIntervalSince1970: 1_607_101_620)

    @Test(
        "A time and a day are drawn in the script's own digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func timestampText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        for style in [TimestampText.Style.time, .day] {
            let stamp = TimestampText(Self.longAgo, style: style)
                .environment(\.timeZone, .gmt)
                .environment(\.calendar, Calendar(identifier: .gregorian))
                .textMarkRoom()
            try ComponentScripts.expectNativeDigits(stamp, sample: sample, textSize: textSize, "\(style)")
        }
    }

    /// Days long past, so none is named, whatever day the test runs: each is written as its date, with its weekday
    /// where days aren't named.
    @Test(
        "An arrival's day and range are drawn in the script's own digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func arrivalText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let later = Self.longAgo.addingTimeInterval(2 * 24 * 60 * 60)
        let arrivals: [(String, ArrivalText)] = [
            ("a day", ArrivalText(Self.longAgo...Self.longAgo, namesDays: false)),
            ("a range", ArrivalText(Self.longAgo...later))
        ]
        for (name, arrival) in arrivals {
            let drawn = arrival
                .environment(\.timeZone, .gmt)
                .environment(\.calendar, Calendar(identifier: .gregorian))
                .textMarkRoom()
            try ComponentScripts.expectNativeDigits(drawn, sample: sample, textSize: textSize, name)
        }
    }

    /// Today has no digits: whatever day the test runs on, the style names it in a word, the language's own. Where
    /// midnight passes before the drawings, each draws yesterday's word, which holds both checks alike; only midnight
    /// falling between two of them, a few milliseconds apart, would part them.
    @Test(
        "Today is drawn in the language's own word, with no digits, inside its frame",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func timestampToday(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let today = TimestampText(.now, style: .day).textMarkRoom()
        let native = try ComponentScripts.expectInside(today, textSize: textSize, locale: sample.nativeDigits, "today")
        let latin = try ScriptDrawing.draw(today, textSize: textSize, locale: sample.latinDigits)
        #expect(!ScriptDrawing.differ(native, latin), "today is drawn without digits")
        let english = try ScriptDrawing.draw(today, textSize: textSize, locale: Locale(identifier: "en_IN"))
        #expect(ScriptDrawing.differ(native, english), "today is drawn in the language's word, not in English")
    }

    @Test(
        "A length of time is drawn in the script's own digits, in minutes and seconds and with hours",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func durationText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let lengths: [(String, Duration)] = [("m:ss", .seconds(42)), ("h:mm:ss", .seconds(3_660))]
        for (name, length) in lengths {
            let duration = DurationText(length).textMarkRoom()
            try ComponentScripts.expectNativeDigits(duration, sample: sample, textSize: textSize, name)
        }
    }

    @Test(
        "A running time, which the system counts as it draws it, is drawn in the script's own digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func runningDurationText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // Started an hour, two minutes and five seconds ago: "1:02:05", and counting.
        let running = DurationText(since: .now.addingTimeInterval(-3_725)).textMarkRoom()
        try ComponentScripts.expectNativeDigitsWhileCounting(running, sample: sample, textSize: textSize, "running")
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
            let text = DistanceText(distance).textMarkRoom()
            try ComponentScripts.expectNativeDigits(text, sample: sample, textSize: textSize, name)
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
        let low = StockStatusText(.limited(remaining: 3)).textMarkRoom()
        try ComponentScripts.expectNativeDigits(low, sample: sample, textSize: textSize, "only 3 left")
        try ComponentScripts.expectWhole(low, textSize: textSize, locale: sample.nativeDigits, "only 3 left")
    }

    /// A day long past is written with its year whenever the test runs, so every drawing shows the same words.
    @Test(
        "A pre-order's day is in the script's own digits, and its words and day stay whole in a narrow space",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func stockStatusDay(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let preOrder = StockStatusText(.preOrder(shipsOn: Self.longAgo))
            .environment(\.timeZone, .gmt)
            .environment(\.calendar, Calendar(identifier: .gregorian))
            .textMarkRoom()
        try ComponentScripts.expectNativeDigits(preOrder, sample: sample, textSize: textSize, "ships 4 Dec 2020")
        try ComponentScripts.expectWhole(preOrder, textSize: textSize, locale: sample.nativeDigits, "ships 4 Dec 2020")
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
            let text = MatchHighlightText(sample.words, highlights: highlights).textMarkRoom()
            return try ComponentScripts.expectInside(text, textSize: textSize, locale: locale, "\(highlights)")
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
        let text = MatchHighlightText(sample.title, highlights: [0..<3, 9..<14]).textMarkRoom()
        let width = Self.narrowWidth
        try ComponentScripts.expectInside(text, textSize: textSize, locale: sample.nativeDigits, width: width, "title")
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

    /// Hindi's "क्ष", Tamil's "க்ஷ" and Telugu's "క్ష", each starting a word: "excuse me", "well-being" and "sorry".
    /// Swift counts Hindi's and Telugu's as one character, and Tamil's as two. Tamil's sample takes in its vowel sign,
    /// "க்ஷே", which Swift keeps in the cluster's last character.
    static let all = [
        ClusterSample(language: "hi", words: "क्षमा करें", cluster: "क्ष"),
        ClusterSample(language: "ta", words: "க்ஷேமம்", cluster: "க்ஷே"),
        ClusterSample(language: "te", words: "క్షమించండి", cluster: "క్ష")
    ]
}
