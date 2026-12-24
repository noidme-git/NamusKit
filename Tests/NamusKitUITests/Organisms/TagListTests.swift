import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct TagListTests {
    @Test("Every place a highlighted tag takes is counted")
    func counting() {
        #expect(TagListLook.highlightedCount(["Jazz", "Hiking", "Jazz"], ["Jazz"]) == 2)
        #expect(TagListLook.highlightedCount(["Jazz"], []) == 0)
    }

    /// With nothing highlighted the list was an unnamed container, so VoiceOver never said what it had entered.
    @Test("The list is a container named \"Tags\", with how many are in common as its value while any is")
    func containerWords() {
        let shared = TagListLook.accessibility(highlightedCount: 2)
        #expect(shared.element == .container)
        #expect(shared.englishLabel == "Tags")
        #expect(shared.englishValue == "2 in common")
        #expect(TagListLook.accessibility(highlightedCount: 1).englishValue == "1 in common")
        let none = TagListLook.accessibility(highlightedCount: 0)
        #expect(none.element == .container)
        #expect(none.englishLabel == "Tags")
        #expect(none.value == nil)
    }

    @Test("Tags of any type are drawn and read by the words the app makes of each, and highlighted by identity")
    func typedTags() {
        struct Feature: Hashable {
            let name: String
        }
        let features = [Feature(name: "Waterproof"), Feature(name: "Vegan leather")]
        let list = TagList(features, highlighted: [features[1]]) { Text(verbatim: $0.name) }
        let applied = AppliedAccessibilityReading.values(in: list)
        #expect(applied.count { $0 == TagListLook.highlightedAccessibility } == 1)
        #expect(applied.contains(TagListLook.accessibility(highlightedCount: 1)))
        #expect(TagListLook.highlightedCount(features, [Feature(name: "Waterproof")]) == 1)
    }

    @Test("A highlighted tag reads \"In common\" after its words; the others read only their words")
    func highlightedTags() {
        #expect(TagListLook.highlightedAccessibility.englishValue == "In common")
        let list = TagList(["Hiking", "Jazz", "Travel"], highlighted: ["Jazz"])
        let applied = AppliedAccessibilityReading.values(in: list)
        #expect(applied.count { $0 == TagListLook.highlightedAccessibility } == 1)
        #expect(applied.contains(TagListLook.accessibility(highlightedCount: 1)))
    }

    @Test("A highlighted tag shows its symbol, so it never shows by colour alone")
    func symbol() {
        #expect(TagListTokens().resolvedHighlightSymbol == "person.2")
        #expect(TagListTokens().resolvedHighlightTone == .accent)
        let merged = TagListTokens(highlightTone: .success).overridden(by: TagListTokens(highlightSymbol: "star"))
        #expect(merged == TagListTokens(highlightTone: .success, highlightSymbol: "star"))
    }

    /// Right to left rested on a check that the list drew; this one finds where the highlighted chip's symbol goes.
    @Test(
        "A highlighted tag's symbol leads its words: on the left, or the right right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func symbolLeads(family: Theme.Family) throws {
        // One highlighted tag, its words a probe: they fall after the chip's middle where the symbol leads them.
        let list = TagList([1], highlighted: [1]) { _ in ComponentDirection.probe(ComponentDirection.red) }
        for direction in ComponentDirection.directions {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: false,
                in: list,
                family: family,
                direction: direction
            )
        }
    }
}
