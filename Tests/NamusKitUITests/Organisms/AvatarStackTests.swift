import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AvatarStackTests {
    static let names = ["Ada Lovelace", "Grace Hopper", "Alan Turing", "Katherine Johnson", "Edsger Dijkstra"]

    /// How many faces show, and how many people are counted past them.
    private static func layout(_ count: Int, maximum: Int, total: Int?) -> [Int] {
        let layout = AvatarStackLayout(count: count, maximum: maximum, total: total)
        return [layout.shown, layout.overflow]
    }

    @Test("At most the maximum faces show, at least one, and the rest are counted, from the app's total if given")
    func counts() {
        #expect(Self.layout(2, maximum: 3, total: nil) == [2, 0])
        #expect(Self.layout(5, maximum: 3, total: nil) == [3, 2])
        #expect(Self.layout(3, maximum: 3, total: 120) == [3, 117])
        // A total below the faces given counts as the faces, and a maximum below one shows one.
        #expect(Self.layout(4, maximum: 3, total: 2) == [3, 1])
        #expect(Self.layout(4, maximum: 0, total: nil) == [1, 3])
        #expect(Self.layout(0, maximum: 3, total: nil) == [0, 0])
    }

    @Test("Faces overlap by a third unless the tokens say, and never by more than 60%")
    func overlap() {
        #expect(AvatarStackLook.overlap(AvatarStackTokens(), diameter: 30) == 10)
        #expect(AvatarStackLook.overlap(AvatarStackTokens(overlap: 0.5), diameter: 40) == 20)
        #expect(AvatarStackLook.overlap(AvatarStackTokens(overlap: 0.9), diameter: 40) == 24)
        #expect(AvatarStackLook.overlap(AvatarStackTokens(overlap: -1), diameter: 40) == 0)
    }

    @Test("The cut-out is the surface the view holding the stack gives, else the tokens', else the background")
    func cutOutSurface() {
        let tokens = AvatarStackTokens(cutOutSurface: .card)
        #expect(AvatarStackLook.cutOutSurface(on: .outgoingBubble, tokens: tokens) == .outgoingBubble)
        #expect(AvatarStackLook.cutOutSurface(on: nil, tokens: tokens) == .card)
        #expect(AvatarStackLook.cutOutSurface(on: nil, tokens: AvatarStackTokens()) == .background)
    }

    @Test("VoiceOver reads one element: the names shown and how many more, or the app's label; none, nothing")
    func spokenWords() {
        let named = AvatarStackLook.accessibility(names: Array(Self.names.prefix(3)), overflow: 2, label: nil)
        #expect(named.element == .ignoringParts)
        #expect(named.spokenGivenLabel == "Ada Lovelace, Grace Hopper, Alan Turing, 2 more people")
        let labelled = AvatarStackLook.accessibility(names: ["Ada"], overflow: 4, label: Text(verbatim: "Liked by 5"))
        #expect(labelled.spokenGivenLabel == "Liked by 5")
        #expect(AvatarStackLook.accessibility(names: [], overflow: 0, label: nil).isHidden)
        #expect(AvatarStackLook.accessibility(names: [""], overflow: 0, label: nil).isHidden)
    }

    @Test("As drawn, the stack applies the reading of the faces it shows and the people past them")
    func drawnReading() {
        let stack = AvatarStack(Self.names.map { Avatar($0, size: .small) }, total: 9)
        let applied = AppliedAccessibilityReading.values(in: stack)
        let expected = AvatarStackLook.accessibility(names: Array(Self.names.prefix(3)), overflow: 6, label: nil)
        #expect(applied.contains { AccessibilityWords($0) == AccessibilityWords(expected) })
    }

    @Test(
        "\"More\" takes each language's form for one person and for several",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 more person", five: "5 more people"),
            PluralWordsTests.Reading(language: "hi", one: "1 और व्यक्ति", five: "5 और लोग"),
            PluralWordsTests.Reading(language: "ta", one: "மேலும் 1 பேர்", five: "மேலும் 5 பேர்"),
            PluralWordsTests.Reading(language: "te", one: "మరో 1 వ్యక్తి", five: "మరో 5 మంది")
        ]
    )
    func more(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(KitWords.morePeople(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(KitWords.morePeople(5), in: locale) == reading.five)
    }

    @Test(
        "The faces and their count draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            AvatarStack(Self.names.map { Avatar($0, size: .small) }, total: 120),
            width: 140,
            height: 44,
            family: family,
            direction: direction
        )
    }

    @Test(
        "The first face sits at the leading edge, drawn over the next, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func firstFaceLeads(family: Theme.Family, direction: LayoutDirection) throws {
        let stack = AvatarStack([
            Avatar("Ada Lovelace", image: try ComponentDirection.probeImage(ComponentDirection.red), size: .small),
            Avatar("Grace Hopper", image: try ComponentDirection.probeImage(ComponentDirection.blue), size: .small)
        ])
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: stack,
            family: family,
            direction: direction
        )
        // Two faces of one size: the one drawn over the other shows whole, and covers part of the other.
        let pixels = try ComponentDirection.draw(stack, in: family, direction: direction)
        let first = pixels.count(of: ComponentDirection.red, inColumns: 0..<pixels.width)
        let second = pixels.count(of: ComponentDirection.blue, inColumns: 0..<pixels.width)
        #expect(first > second, "\(family), \(direction): \(first) and \(second)")
    }

    @Test("Faces with initials in each script fit a narrow phone at the largest text size", arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.expectInside(
            AvatarStack([Avatar(sample.name, size: .small), Avatar(sample.name)], total: 7),
            textSize: .accessibility5,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
    }
}
