import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The theme picker's samples show the surfaces the app chooses: a card and both bubbles unless it says otherwise,
/// drawn exactly as they were before the app could choose.
@MainActor
struct ThemePickerSurfacesTests {
    /// The space inside a sample in these drawings: the theme's small space at the regular density.
    static let padding: CGFloat = 8

    /// A sample drawn as the picker drew every sample before the app could choose its surfaces: the known-good
    /// drawing the default is held to.
    private struct EarlierSample: View {
        let padding: CGFloat

        @Environment(\.resolvedTheme) private var theme

        var body: some View {
            let outgoing = BubbleShape(side: .trailing, run: .alone, in: theme)
            let incoming = BubbleShape(side: .leading, run: .alone, in: theme)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                Text(verbatim: ThemePickerLook.sampleText)
                    .textRole(.headline)
                    .padding(padding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surface(.card)
                Text(verbatim: ThemePickerLook.sampleText)
                    .textRole(.body)
                    .padding(.horizontal, padding)
                    .padding(.vertical, theme.spacing.xxSmall)
                    .padding(.trailing, outgoing.tailWidth)
                    .surface(.outgoingBubble, in: outgoing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text(verbatim: ThemePickerLook.sampleText)
                    .textRole(.body)
                    .padding(.horizontal, padding)
                    .padding(.vertical, theme.spacing.xxSmall)
                    .padding(.leading, incoming.tailWidth)
                    .surface(.incomingBubble, in: incoming)
            }
            .padding(padding)
            .fixedSize()
            .surface(.background, in: SurfaceShape.roundedRectangle(radius: theme.corners.medium))
        }
    }

    @Test(
        "Unless the app chooses, a sample is a card and both bubbles, drawn exactly as before, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func standardSampleIsUnchanged(family: Theme.Family, direction: LayoutDirection) throws {
        let earlier = try ComponentDirection.draw(
            EarlierSample(padding: Self.padding),
            in: family,
            direction: direction
        )
        let sample = ThemeSample(padding: Self.padding, surfaces: [.card, .outgoingBubble, .incomingBubble])
        let now = try ComponentDirection.draw(sample, in: family, direction: direction)
        #expect(now.matches(earlier), "\(family), \(direction)")
    }

    @Test("Given no surfaces, or an empty list, a picker draws its samples as a card and both bubbles")
    func defaultIsTheStandardSurfaces() throws {
        func drawn(_ surfaces: [SurfaceRole]?) throws -> Pixels {
            let families: [Theme.Family] = [.glass, .outlined]
            let picker = if let surfaces {
                ThemePicker(
                    families: families,
                    surfaces: surfaces,
                    selection: .constant(.glass),
                    appearance: .constant(.light)
                )
            } else {
                ThemePicker(families: families, selection: .constant(.glass), appearance: .constant(.light))
            }
            return try ComponentDirection.draw(picker.frame(width: 340), in: .solid, direction: .leftToRight)
        }
        let standard = try drawn([.card, .outgoingBubble, .incomingBubble])
        #expect(try drawn(nil).matches(standard), "not given")
        #expect(try drawn([]).matches(standard), "given none")
    }

    @Test("A sample shows each surface the app chooses once, in the app's order, and the standard three for none")
    func chosenSurfacesOnce() {
        #expect(ThemePickerLook.sampled([.field, .card, .field, .chip]) == [.field, .card, .chip])
        #expect(ThemePickerLook.sampled([]) == [.card, .outgoingBubble, .incomingBubble])
    }

    /// A shop with no conversations shows a card, a field and a chip; each surface adds to the sample's height.
    @Test("A sample of more surfaces is taller, and one without the bubbles draws none of their tails")
    func chosenSurfacesAreDrawn() throws {
        func height(_ surfaces: [SurfaceRole]) throws -> Int {
            let sample = ThemeSample(padding: Self.padding, surfaces: surfaces)
            return try ComponentDirection.draw(sample, in: .solid, direction: .leftToRight).height
        }
        #expect(try height([.card]) < height([.card, .field]))
        #expect(try height([.card, .field]) < height([.card, .field, .chip]))
        let shop = try ComponentDirection.draw(
            ThemeSample(padding: Self.padding, surfaces: [.card, .field, .chip]),
            in: .glass,
            direction: .leftToRight
        )
        let bubble = Theme.Family.glass.theme.palette(for: .light)[.accent].surface
        #expect(shop.centreColumn(of: bubble) == nil, "no outgoing bubble's accent fill")
    }

    @Test(
        "With the app's surfaces it draws inside its frame in both directions, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawsChosenSurfaces(family: Theme.Family, direction: LayoutDirection) throws {
        let picker = ThemePicker(
            surfaces: [.card, .field, .chip, .sheet],
            selection: .constant(family),
            appearance: .constant(.system)
        )
        try ComponentDirection.expectDraws(picker, width: 340, height: 420, family: family, direction: direction)
    }

    @Test(
        "With the app's surfaces it draws inside a narrow phone, at the largest text size too",
        arguments: ScriptRenderingTests.textSizes
    )
    func chosenSurfacesLargestText(textSize: DynamicTypeSize) throws {
        let picker = ThemePicker(
            surfaces: [.card, .field, .chip],
            selection: .constant(.glass),
            appearance: .constant(.system)
        )
        try ComponentScripts.expectInside(picker, textSize: textSize, width: ComponentScripts.narrowWidth)
    }

    @Test("Whatever surfaces the samples show, VoiceOver reads each as its family's button, the sample left out")
    func chosenSurfacesReadTheSame() {
        let picker = ThemePicker(
            families: [.glass, .solid],
            surfaces: [.field, .chip],
            selection: .constant(.solid),
            appearance: .constant(.system)
        )
        let applied = AppliedAccessibilityReading.values(in: picker.frame(width: 340))
        #expect(applied.contains(ThemePickerLook.familiesAccessibility))
        #expect(applied.contains(ThemePickerLook.choiceAccessibility(.glass, isSelected: false)))
        #expect(applied.contains(ThemePickerLook.choiceAccessibility(.solid, isSelected: true)))
    }
}
