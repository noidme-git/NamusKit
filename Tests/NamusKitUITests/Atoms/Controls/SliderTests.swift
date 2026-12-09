import SwiftUI
import Testing
@testable import NamusKitUI

struct SliderTrackTests {
    @Test("The filled part is kept within the track", arguments: [
        (-0.5...0.4, 0.0...0.4), (0.2...1.5, 0.2...1.0), (1.2...1.5, 1.0...1.0), (-2.0 ... -1.0, 0.0...0.0),
        (0.25...0.75, 0.25...0.75)
    ])
    func span(filled: ClosedRange<Double>, expected: ClosedRange<Double>) {
        #expect(SliderTrackLook.span(filled) == expected)
    }

    @Test("A share that isn't a number counts as the track's start")
    func notANumber() {
        let filled = ClosedRange(uncheckedBounds: (lower: Double.nan, upper: 0.5))
        #expect(SliderTrackLook.span(filled) == 0...0.5)
    }

    @Test("The filled part is the tone's text colour, or the kit's disabled colour while disabled",
          arguments: Tone.allCases)
    func fillColour(tone: Tone) {
        let palette = Theme.glass.palette(for: .light)
        #expect(SliderTrackLook.fill(tone: tone, isEnabled: true, in: palette) == palette[tone].text)
        #expect(SliderTrackLook.fill(tone: tone, isEnabled: false, in: palette) == palette.secondaryText)
    }

    @Test("The filled part shows on every surface, in every tone, for every brand and appearance")
    func fillShows() {
        for testCase in ContrastCases.cases {
            for tone in Tone.allCases {
                for isEnabled in [true, false] {
                    let colour = SliderTrackLook.fill(tone: tone, isEnabled: isEnabled, in: testCase.palette)
                    for surface in testCase.surfaces {
                        let ratio = colour.contrastRatio(with: surface)
                        #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), \(tone), on \(surface): \(ratio)")
                    }
                }
            }
        }
    }
}

struct SliderThumbTests {
    @Test("A thumb asks for the floating control's surface, which people act on, a level higher while dragged")
    func request() {
        let resting = SliderThumbLook.request(isDragging: false, isEnabled: true)
        #expect(resting.role == .floatingControl)
        #expect(resting.isInteractive)
        #expect(resting.raise == 0)
        #expect(resting.content == .standard)
        #expect(resting.showsBoundary)
        #expect(SliderThumbLook.request(isDragging: true, isEnabled: true).raise == 1)
        #expect(SliderThumbLook.request(isDragging: false, isEnabled: false).content == .disabled)
    }

    /// A white thumb on the solid family's white background had no edge and no shadow: only the track showed it. Then
    /// glass that Reduce Transparency turned solid drew its separator, about 1.7:1 on white, over the thumb's own
    /// outline, so the edge drawn is what's checked here: the surface's.
    @Test(
        "Every built-in theme shows a thumb's boundary, with Reduce Transparency or not: glass, or an edge at 3:1",
        arguments: ThemeFamily.allCases, [false, true]
    )
    func boundaryShows(family: ThemeFamily, reducesTransparency: Bool) throws {
        let settings = AccessibilityPreferences(reducesTransparency: reducesTransparency)
        for appearance in Appearance.allCases {
            let palette = family.theme.palette(for: appearance)
            let check = ContrastCases.Case(palette: palette, appearance: appearance, name: "\(family), \(appearance)")
            for (isDragging, isEnabled) in [(false, true), (true, true), (false, false)] {
                let request = SliderThumbLook.request(isDragging: isDragging, isEnabled: isEnabled)
                let look = SurfaceLook(request, in: family.theme, appearance: appearance, settings: settings)
                guard look.liquidGlass == nil else { continue }
                let edge = try #require(look.edge, "\(check.name)")
                #expect(edge.width >= .thin, "\(check.name)")
                for background in check.surfaces {
                    let ratio = edge.color.contrastRatio(with: background)
                    #expect(check.nonText.isMet(by: ratio), "\(check.name), on \(background): \(ratio)")
                }
            }
        }
    }

    @Test("Where the theme's edges on controls are thicker, a thumb's edge is too")
    func edgeFollowsTheTheme() throws {
        let settings = AccessibilityPreferences(reducesTransparency: true)
        let request = SliderThumbLook.request(isDragging: false, isEnabled: true)
        let edge = try #require(SurfaceLook(request, in: .highContrast, appearance: .light, settings: settings).edge)
        #expect(edge.width == .thick)
    }

    @Test("A dragged thumb grows only where controls settle and it isn't Liquid Glass")
    func scale() {
        let grown = SliderMetrics.draggingScale
        #expect(SliderThumbLook.scale(isDragging: true, drawsGlass: false, motion: .standard) == grown)
        #expect(SliderThumbLook.scale(isDragging: false, drawsGlass: false, motion: .standard) == 1)
        #expect(SliderThumbLook.scale(isDragging: true, drawsGlass: true, motion: .standard) == 1)
        #expect(SliderThumbLook.scale(isDragging: true, drawsGlass: false, motion: .reduced) == 1)
    }

    @Test("The slider's parts grow with larger text, up to half as large again, and keep their size for smaller text",
          arguments: [(CGFloat(0.8), CGFloat(28)), (1, 28), (1.25, 35), (3, 42), (.nan, 28)])
    func growth(textScale: CGFloat, side: CGFloat) {
        #expect(SliderMetrics.scaled(SliderMetrics.thumbSide, textScale: textScale) == side)
    }
}
