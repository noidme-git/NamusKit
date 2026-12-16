import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Its parts as people meet them: the slider's values as VoiceOver reads them, and the one entry a move of it writes
/// once it settles.
extension FacetSectionTests {
    /// VoiceOver read the form shown over the track, "₹1,000", where every price elsewhere reads "1,000 Indian rupees".
    @Test(
        "VoiceOver reads a range's values in words: money with its currency's name, lengths with their units",
        arguments: [
            (FilterFacet.RangeFormat.number, 2_000.0, "en_US", "2,000"),
            (.currency(code: "INR"), 1_000, "en_IN", "1,000 Indian rupees"),
            (.currency(code: "INR"), 499.5, "en_IN", "499.50 Indian rupees"),
            (.currency(code: "USD"), 5, "en_US", "5 US dollars"),
            (.percent, 0.1, "en_US", "10%"),
            (.length(.centimeters, usage: .asProvided), 170, "en_US", "170 centimeters")
        ]
    )
    func spokenValues(format: FilterFacet.RangeFormat, value: Double, locale: String, spoken: String) {
        #expect(FacetValueStyle(format, reading: .spoken).locale(Locale(identifier: locale)).format(value) == spoken)
    }

    @Test("A range facet's thumbs read their values as every price is read, over a track that shows them as written")
    func spokenThumbs() {
        var chosen = FilterSelection()
        chosen.set(.range(1_000...2_000), for: Self.price)
        let applied = AppliedAccessibilityReading.values(in: FacetSection(Self.price, selection: .constant(chosen)))
        let spoken = FacetValueStyle(.currency(code: "INR"), reading: .spoken)
        let title = Text(verbatim: "Price")
        #expect(applied.contains(RangeSliderLook.thumbAccessibility(.lower, title: title, value: 1_000, format: spoken)))
        #expect(applied.contains(RangeSliderLook.thumbAccessibility(.upper, title: title, value: 2_000, format: spoken)))
        let shown = FacetValueStyle(.currency(code: "INR"))
        #expect(!applied.contains(RangeSliderLook.thumbAccessibility(.lower, title: title, value: 1_000, format: shown)))
    }

    /// A drag wrote `changed` for each step its finger crossed, as the choice changed under it.
    @Test("A range facet writes its change once a person's move settles, never for each step of a drag")
    func rangeChangedOnceSettled() throws {
        let log = ComponentLog()
        func section(upTo upper: Decimal) -> some View {
            var chosen = FilterSelection()
            chosen.set(.range(0...upper), for: Self.price)
            return FacetSection(Self.price, selection: .constant(chosen)).log(log.log)
        }
        let stage = Stage(section(upTo: 5_000))
        for upper in stride(from: 4_900, through: 4_000, by: -100) {
            stage.show(section(upTo: Decimal(upper)))
        }
        #expect(Self.sectionEntries(log).isEmpty, "ten steps of a drag write nothing")
        let selection = HeldValue(FilterSelection())
        let drawn = DrawnAccessibility(
            FacetSection(Self.price, selection: selection.binding).log(log.log).frame(width: 320)
        )
        try drawn.adjust(.decrement)
        #expect(Self.sectionEntries(log).isEmpty, "a step refused at the lower bound moves nothing")
        try drawn.adjust(.increment)
        #expect(selection.value.choice(for: Self.price) == .range(100...5_000))
        #expect(Self.sectionEntries(log) == [LogCoverageTests.Written(.debug, "changed facet=<redacted>")])
    }
}
