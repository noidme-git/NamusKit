import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// An option marked by the app, such as a review topic's sentiment: a symbol before its title and the chip in a tone,
/// never colour alone, with the app's words for it read after the title.
@MainActor
struct ChipGroupMarkTests {
    /// A topic people praise.
    static let positive = FilterFacet.OptionMark(
        systemImage: "hand.thumbsup.fill",
        tone: .success,
        accessibilityLabel: Text(verbatim: "Positive")
    )
    /// A topic people complain about.
    static let negative = FilterFacet.OptionMark(
        systemImage: "hand.thumbsdown.fill",
        tone: .danger,
        accessibilityLabel: Text(verbatim: "Negative")
    )

    /// A group of one option titled `title`, with `mark`, chosen or not.
    static func group(_ title: Text, mark: FilterFacet.OptionMark?, isChosen: Bool = false) -> some View {
        ChipGroup(
            String("Topics"),
            options: [FilterFacet.Option(id: "battery", title: title, mark: mark)],
            selection: .constant(isChosen ? ["battery"] : [])
        )
        .frame(width: 280)
    }

    @Test("An option keeps the mark the app gave, none by default, and a marked option is another value")
    func value() {
        let plain = FilterFacet.Option(id: "battery", title: Text(verbatim: "Battery"))
        #expect(plain.mark == nil)
        var marked = plain
        marked.mark = Self.positive
        #expect(marked != plain)
        #expect(marked.mark?.tone == .success)
        #expect(marked.mark?.systemImage == "hand.thumbsup.fill")
        let made = FilterFacet.Option(id: "battery", title: Text(verbatim: "Battery"), count: 4, mark: Self.negative)
        #expect(made.mark == Self.negative)
        #expect(made.count == 4)
    }

    @Test("A marked chip reads its title, then the app's words for the mark, then Unavailable; Voice Control the title")
    func reading() {
        let options = [
            FilterFacet.Option(id: "battery", title: Text(verbatim: "Battery"), mark: Self.positive),
            FilterFacet.Option(id: "screen", title: Text(verbatim: "Screen"))
        ]
        let applied = AppliedAccessibilityReading.values(
            in: ChipGroup(String("Topics"), options: options, selection: .constant([]))
        )
        let marked = ChipGroupLook.chipAccessibility(isUnavailable: false, mark: Text(verbatim: "Positive"))
        #expect(applied.contains(marked))
        #expect(AccessibilityWords(marked).value == "Positive")
        #expect(AccessibilityWords(marked).label == nil, "the chip's own title, as drawn")
        #expect(applied.contains(ChipGroupLook.chipAccessibility(isUnavailable: false)), "the chip without a mark")
        let unavailable = ChipGroupLook.chipAccessibility(isUnavailable: true, mark: Text(verbatim: "Negative"))
        #expect(AccessibilityWords(unavailable).value == "Negative, Unavailable")
        let counted = ChipGroupLook.chipAccessibility(
            isUnavailable: false,
            countedTitle: Text(verbatim: "Battery"),
            mark: Text(verbatim: "Positive")
        )
        #expect(AccessibilityWords(counted).value == "Positive")
        #expect(AccessibilityWords(counted).inputLabels == ["Battery"])
        #expect(applied.contains(ChipToggle.accessibility(isOn: false)), "still read as a toggle")
    }

    @Test("The mark's symbol says nothing of its own, the app's words do: one more part hidden, none read as an image")
    func symbolSilent() {
        let plain = AppliedAccessibilityReading.values(in: Self.group(Text(verbatim: "Battery"), mark: nil))
        let marked = AppliedAccessibilityReading.values(in: Self.group(Text(verbatim: "Battery"), mark: Self.positive))
        let hidden = { (applied: [ViewAccessibility]) in applied.filter { $0 == .hidden }.count }
        #expect(hidden(marked) - hidden(plain) == 1, "the symbol, hidden")
        #expect(!marked.contains { $0.traits.contains(.isImage) }, "the sentiment read once, in the chip's value")
    }

    @Test(
        "A marked chip leads its title with the mark's symbol, chosen or not, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func symbolLeads(family: Theme.Family, direction: LayoutDirection) throws {
        func titleCentre(mark: FilterFacet.OptionMark?, isChosen: Bool) throws -> Double {
            let probe = ComponentDirection.probe(ComponentDirection.red)
            let pixels = try ComponentDirection.draw(
                Self.group(probe, mark: mark, isChosen: isChosen),
                in: family,
                direction: direction
            )
            return try #require(pixels.centreColumn(of: ComponentDirection.red), "the title draws")
        }
        for isChosen in [false, true] {
            let plain = try titleCentre(mark: nil, isChosen: isChosen)
            let marked = try titleCentre(mark: Self.positive, isChosen: isChosen)
            // The symbol takes room before the title: further from the leading edge, at least a few points.
            let moved = direction == .leftToRight ? marked - plain : plain - marked
            #expect(moved > 8, "\(family), \(direction), chosen \(isChosen): \(moved)")
        }
    }

    @Test("A marked chip is drawn in its tone's quiet colours until it's chosen, when the selection's win")
    func tone() throws {
        let palette = Theme.solid.palette(for: .light)
        let quiet = palette.success.surface
        try #require(!quiet.isClose(to: palette.fill))
        func quietInk(mark: FilterFacet.OptionMark?, isChosen: Bool) throws -> Int {
            let pixels = try ComponentDirection.draw(
                Self.group(Text(verbatim: "Battery"), mark: mark, isChosen: isChosen),
                in: .solid,
                direction: .leftToRight
            )
            return pixels.count(of: quiet, inColumns: 0..<pixels.width)
        }
        #expect(try quietInk(mark: Self.positive, isChosen: false) > 0)
        #expect(try quietInk(mark: nil, isChosen: false) == 0)
        #expect(try quietInk(mark: Self.positive, isChosen: true) == 0, "selection wins over a tone")
    }

    @Test("Drawing marked chips writes nothing of the mark: the group's entries are as they were")
    func log() {
        let log = ComponentLog()
        let mark = FilterFacet.OptionMark(
            systemImage: "hand.thumbsup.fill",
            tone: .success,
            accessibilityLabel: Text(verbatim: "mark-words")
        )
        _ = Stage(Self.group(Text(verbatim: "Battery"), mark: mark).log(log.log))
        #expect(!log.sink.entries.contains { $0.message.contains("mark-words") })
        #expect(!log.sink.entries.contains { $0.message.contains("hand.thumbsup") })
    }

    @Test(
        "A marked chip in each script shows whole, wrapping at the largest sizes, inside the group",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let width = textSize.isAccessibilitySize ? ScriptRenderingTests.labelWidth : nil
        let chipTitle = textSize.isAccessibilitySize ? sample.title : sample.label
        try ScriptRenderingTests.checkTitle(chipTitle, textSize: textSize, width: width) { title in
            ChipGroup(
                Text(verbatim: "S"),
                options: [FilterFacet.Option(id: "one", title: title, mark: Self.positive)],
                selection: .constant(nil)
            )
        }
    }
}
