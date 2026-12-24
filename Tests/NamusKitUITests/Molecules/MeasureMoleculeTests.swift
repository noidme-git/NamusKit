import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The scale indicator.
@MainActor
struct MeasureMoleculeTests {
    // MARK: - Scale indicator

    @Test("A scale reads as one element, the app's spoken value alone, with its line and words left out")
    func scaleWords() {
        let indicator = ScaleIndicator(
            value: 0.62,
            leading: Text(verbatim: "Runs small"),
            trailing: Text(verbatim: "Runs large"),
            accessibilityValue: Text(verbatim: "Fit: slightly large")
        )
        let accessibility = ScaleIndicatorLook.accessibility(Text(verbatim: "Fit: slightly large"))
        #expect(accessibility.element == .ignoringParts)
        #expect(AccessibilityWords(accessibility).label == "Fit: slightly large")
        #expect(accessibility.minimumHitSide == nil, "people read it; they don't act on it")
        #expect(AppliedAccessibilityReading.values(in: indicator.frame(width: 300)).contains(accessibility))
    }

    @Test(
        "The marker stays wholly on the line, from the leading end at 0 to the trailing end at 1",
        arguments: [(0.0, 0.0), (0.5, 45.0), (1.0, 90.0), (-1.0, 0.0), (3.0, 90.0), (Double.nan, 0.0)]
    )
    func markerOffset(value: Double, offset: Double) {
        #expect(ScaleIndicatorLook.markerOffset(value, width: 100, diameter: 10) == CGFloat(offset))
        #expect(ScaleIndicatorLook.markerOffset(value, width: 6, diameter: 10) == 0, "a line narrower than the marker")
    }

    @Test("A scale writes nothing: the value and its words are the app's")
    func scaleSilent() {
        let log = ComponentLog()
        _ = Stage(
            ScaleIndicator(
                value: 0.5,
                leading: Text(verbatim: "Mild"),
                trailing: Text(verbatim: "Hot"),
                accessibilityValue: Text(verbatim: "Medium")
            )
            .log(log.log)
        )
        #expect(log.written.isEmpty)
    }

    @Test("A scale's tokens set its marker, its words' role and its space, over the theme's")
    func scaleTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ScaleIndicatorTokens()
        #expect(standard.resolvedMarkerTone == .accent)
        #expect(standard.resolvedMarkerSize == .large)
        #expect(standard.resolvedLabelTextRole == .secondary)
        #expect(standard.spacing(in: theme) == theme.spacing.xSmall)
        let custom = standard.overridden(by: ScaleIndicatorTokens(markerTone: .warning, markerSize: .regular))
        #expect(custom.resolvedMarkerTone == .warning)
        #expect(custom.resolvedMarkerSize == .regular)
        #expect(custom.resolvedLabelTextRole == .secondary)
        let components = Theme.Components(scaleIndicator: custom)
        #expect(Theme.Components().names(differingFrom: components) == ["scaleIndicator"])
    }
}
