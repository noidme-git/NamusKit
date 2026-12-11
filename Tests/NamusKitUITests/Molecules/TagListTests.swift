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

    @Test("The list is a container named for how many tags are in common, and unnamed while none is")
    func containerWords() {
        let shared = TagListLook.accessibility(highlightedCount: 2)
        #expect(shared.element == .container)
        #expect(shared.englishLabel == "2 in common")
        #expect(TagListLook.accessibility(highlightedCount: 1).englishLabel == "1 in common")
        let none = TagListLook.accessibility(highlightedCount: 0)
        #expect(none.element == .container)
        #expect(none.label == .own)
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
}
