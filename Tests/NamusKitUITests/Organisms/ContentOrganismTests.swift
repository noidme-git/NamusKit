import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A fact row: what it reads, writes and draws.
@MainActor
struct ContentOrganismTests {
    @Test("A fact row's label is quieter than its value, and a total's both stand out")
    func factRoles() {
        #expect(FactRowTokens().roles(isEmphasized: false) == (label: .secondary, value: .body))
        #expect(FactRowTokens().roles(isEmphasized: true) == (label: .emphasis, value: .emphasis))
        let price = FactRowTokens(emphasizedTextRole: .price).roles(isEmphasized: true)
        #expect(price == (label: .price, value: .price))
    }

    @Test("A fact row is one element; a concealed value reads \"Hidden\", never what stands in for it")
    func factWords() {
        let shown = FactRow(Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: "5′ 8″"))))
        #expect(AppliedAccessibilityReading.values(in: shown).contains(FactRowLook.accessibility))
        let concealed = FactRow(Fact(id: "income", label: Text(verbatim: "Income"), value: .concealed))
        let applied = AppliedAccessibilityReading.values(in: concealed)
        let cover = ConcealedLook.coverAccessibility(label: Text(ConcealedLook.hidden))
        #expect(applied.contains { $0 == cover && AccessibilityWords($0).label == "Hidden" })
        #expect(applied.contains(ConcealedLook.contentAccessibility(isConcealed: true)))
    }

    @Test(
        "A fact row's value is at the trailing edge and its label at the leading one, in both directions",
        arguments: Theme.Family.allCases
    )
    func factMirrors(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        // The label is in the secondary text colour and the value in the primary one.
        let row = FactRow(Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: "175"))))
            .frame(width: 300)
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let value = try #require(
                try ComponentDirection.centre(of: palette.primaryText, in: row, family: family, direction: direction)
            )
            let label = try #require(
                try ComponentDirection.centre(of: palette.secondaryText, in: row, family: family, direction: direction)
            )
            if direction == .leftToRight {
                #expect(value > 0.6 && label < 0.4, "\(family)")
            } else {
                #expect(value < 0.4 && label > 0.6, "\(family)")
            }
        }
    }

    @Test("A fact's value hidden and then shown writes that change, never its label or value")
    func factConcealment() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let words = LogCoverageTests.appText
        func row(_ value: Fact.Value) -> some View {
            FactRow(Fact(id: words, label: Text(verbatim: words), value: value)).log(log)
        }
        let stage = Stage(row(.concealed))
        stage.show(row(.shown(Text(verbatim: words))))
        #expect(sink.entries.map(\.message) == ["concealment from=concealed to=shown"])
        #expect(sink.entries.map(\.category) == [ConcealedEvents.category])
    }
}
