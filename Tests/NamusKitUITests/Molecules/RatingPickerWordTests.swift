import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A rating picker given the app's words for its ratings: the word each rating shows under the stars, what VoiceOver
/// reads, that the picker keeps one height as the word changes, its place either way round, and its logs.
@MainActor
struct RatingPickerWordTests {
    /// The app's words for one to five stars, as a review form gives them.
    static let words = ["Hated it", "Disliked it", "It was fine", "Liked it", "Loved it"].map { Text(verbatim: $0) }

    /// The adjustable element VoiceOver reads of `picker`.
    static func element(of picker: some View) -> ViewAccessibility? {
        AppliedAccessibilityReading.values(in: picker).first { $0.adjustment != nil }
    }

    @Test("Each rating shows the app's word for it; no rating, or a rating past the words given, shows none")
    func wordForEachRating() {
        #expect(RatingPickerLook.word(for: 0, in: Self.words) == nil)
        for rating in 1...5 {
            #expect(RatingPickerLook.word(for: rating, in: Self.words) == Self.words[rating - 1])
        }
        #expect(RatingPickerLook.word(for: 4, in: Array(Self.words.prefix(3))) == nil)
        #expect(RatingPickerLook.word(for: 2, in: []) == nil)
        #expect(RatingPickerLook.word(for: -1, in: Self.words) == nil)
    }

    @Test("VoiceOver hears the word after the rating, \"4 of 5, Liked it\", and \"No rating\" before one is chosen")
    func spoken() {
        let liked = Self.element(of: RatingPicker(selection: .constant(4), labels: Self.words))
        #expect(liked?.label.words?.spokenEnglish == "Rating")
        #expect(liked?.value?.spokenEnglish == "4 of 5, Liked it")
        let unrated = Self.element(of: RatingPicker(selection: .constant(0), labels: Self.words))
        #expect(unrated?.value?.spokenEnglish == "No rating")
        // Past the words the app gave, the rating reads as it always has.
        let past = Self.element(of: RatingPicker(selection: .constant(5), labels: Array(Self.words.prefix(2))))
        #expect(past?.value?.spokenEnglish == "5 of 5")
        let titled = Self.element(of: RatingPicker(String("Delivery"), selection: .constant(2), labels: Self.words))
        #expect(titled?.label.words?.spokenEnglish == "Delivery")
        #expect(titled?.value?.spokenEnglish == "2 of 5, Disliked it")
        #expect(titled?.inputLabels.map(\.spokenEnglish) == ["Delivery"])
    }

    @Test("Without words, a picker reads and draws as it always has")
    func withoutWords() throws {
        let plain = RatingPickerLook.accessibility(title: RatingPickerLook.defaultTitle, rating: 4, maximum: 5)
        #expect(plain.englishValue == "4 of 5")
        let drawn = try #require(OffscreenDrawing.image(of: RatingPicker(selection: .constant(4)).theme(.solid)))
        let empty = try #require(OffscreenDrawing.image(of: RatingPicker(selection: .constant(4), labels: [])
            .theme(.solid)))
        #expect(drawn.width == empty.width && drawn.height == empty.height)
    }

    @Test("Only the rating's word shows; none shows before a rating, or past the words given")
    func onlyTheRatingsWord() throws {
        let red = ComponentDirection.red
        let blue = ComponentDirection.blue
        let words = [ComponentDirection.probe(blue), ComponentDirection.probe(red)]
        func drawn(_ rating: Int) throws -> Pixels {
            try ComponentDirection.draw(
                RatingPicker(selection: .constant(rating), labels: words),
                in: .solid,
                direction: .leftToRight
            )
        }
        let none = try drawn(0)
        #expect(none.rows(showing: red).isEmpty && none.rows(showing: blue).isEmpty)
        let first = try drawn(1)
        #expect(!first.rows(showing: blue).isEmpty && first.rows(showing: red).isEmpty)
        let second = try drawn(2)
        #expect(!second.rows(showing: red).isEmpty && second.rows(showing: blue).isEmpty)
        let past = try drawn(3)
        #expect(past.rows(showing: red).isEmpty && past.rows(showing: blue).isEmpty)
    }

    /// Every word the app gave was laid out, so a word past the last star, which can never show, still set how wide
    /// and tall the picker was.
    @Test("Words past the last star are left out: they never show, and take no room")
    func wordsPastTheLastStar() throws {
        let three = Array(Self.words.prefix(3))
        let past = Text(verbatim: String(repeating: "A word past the last star ", count: 6))
        func drawn(_ labels: [Text]) throws -> CGImage {
            try #require(OffscreenDrawing.image(of: RatingPicker(selection: .constant(3), maximum: 3, labels: labels)
                .theme(.solid)))
        }
        let fitted = try drawn(three)
        let padded = try drawn(three + [past])
        #expect(padded.width == fitted.width && padded.height == fitted.height)
    }

    /// The word appearing under the stars as the first one is chosen would push what's below the picker down.
    @Test("The picker keeps one height whichever word shows, or none, so nothing below it moves")
    func oneHeight() throws {
        func height(_ rating: Int, labels: [Text]) throws -> Int {
            let picker = RatingPicker(selection: .constant(rating), labels: labels)
            return try ComponentDirection.draw(picker, in: .glass, direction: .leftToRight).height
        }
        let unrated = try height(0, labels: Self.words)
        #expect(try height(2, labels: Self.words) == unrated)
        #expect(try height(4, labels: Self.words) == unrated)
        #expect(try height(4, labels: []) < unrated)
    }

    @Test(
        "The word sits under the stars, at their leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func wordUnderTheStars(family: Theme.Family, direction: LayoutDirection) throws {
        let picker = RatingPicker(selection: .constant(1), labels: [ComponentDirection.probe(ComponentDirection.red)])
        let pixels = try ComponentDirection.draw(picker, in: family, direction: direction)
        let star = family.theme.palette(for: .light).warning.text
        let word = try #require(pixels.rows(showing: ComponentDirection.red).min(), "\(family), \(direction)")
        let stars = try #require(pixels.rows(showing: star).max(), "\(family), \(direction)")
        #expect(word > stars, "\(family), \(direction): the word starts at row \(word), the stars end at \(stars)")
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: picker,
            family: family,
            direction: direction
        )
    }

    @Test("A long word wraps to the width the picker is given, and stays inside it at every text size")
    func longWords() throws {
        let long = [Text(verbatim: String(repeating: "Better than I hoped for, and on time. ", count: 3))]
        func height(_ labels: [Text]) throws -> Int {
            let picker = RatingPicker(selection: .constant(1), labels: labels).frame(width: 280, alignment: .leading)
            return try ComponentDirection.draw(picker, in: .glass, direction: .leftToRight).height
        }
        #expect(try height(long) > height([Text(verbatim: "Liked it")]))
        for textSize in ScriptRenderingTests.textSizes {
            try ComponentScripts.expectInside(
                RatingPicker(selection: .constant(1), labels: long),
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
        }
    }

    @Test("A picker with words writes what it always did, and never the words", arguments: [false, true])
    func logs(hasWords: Bool) {
        let log = ComponentLog()
        let appText = LogCoverageTests.appText
        let labels = hasWords ? Array(repeating: Text(verbatim: appText), count: 5) : []
        func picker(_ rating: Int) -> some View {
            RatingPicker(selection: .constant(rating), labels: labels).log(log.log)
        }
        let stage = Stage(picker(0))
        stage.show(picker(3))
        #expect(log.written == [LogCoverageTests.Written(.debug, "valueChanged value=3")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(appText) })
    }

    @Test(
        "Its words in Hindi, Tamil and Telugu show whole, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            RatingPicker(selection: .constant(1), labels: [title])
        }
    }
}
