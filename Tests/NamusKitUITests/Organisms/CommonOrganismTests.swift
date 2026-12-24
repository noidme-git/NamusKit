import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The feature row.
@MainActor
struct CommonOrganismTests {
    @Test("A feature row reads as one element, its title then its detail, with its icon skipped")
    func featureRowWords() {
        #expect(FeatureRowLook.accessibility.element == .combined)
        let row = FeatureRow(String("Private by design"), detail: Text(verbatim: "Sealed"), systemImage: "lock.fill")
        let applied = AppliedAccessibilityReading.values(in: row.frame(width: 340))
        #expect(applied.contains(FeatureRowLook.accessibility))
        #expect(applied.contains(.hidden), "the icon")
    }

    @Test(
        "A feature row's icon leads its words: the words trail, on the right left to right, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func featureRowRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let row = FeatureRow(ComponentDirection.probe(ComponentDirection.red), systemImage: "lock.fill")
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: false,
            in: row,
            family: family,
            direction: direction
        )
    }

    @Test("A feature row's tokens set its icon's shape and size, its roles and its space, over the theme's")
    func featureRowTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = FeatureRowTokens()
        #expect(standard.resolvedIconShape == .roundedSquare)
        #expect(standard.resolvedIconTextStyle == .title2)
        #expect(standard.roles.title == .headline)
        #expect(standard.roles.detail == .secondary)
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        let custom = standard.overridden(by: FeatureRowTokens(iconShape: .circle, titleTextRole: .body))
        #expect(custom.resolvedIconShape == .circle)
        #expect(custom.roles.title == .body)
        #expect(custom.roles.detail == .secondary)
        #expect(Theme.Components().names(differingFrom: Theme.Components(featureRow: custom)) == ["featureRow"])
    }
}
