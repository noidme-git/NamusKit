import SwiftUI
import Testing
@testable import NamusKitUI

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
        arguments: Theme.Family.allCases, [false, true]
    )
    func boundaryShows(family: Theme.Family, reducesTransparency: Bool) throws {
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

    @Test("A dragged thumb grows by the scale it's given, only where controls settle and it isn't Liquid Glass")
    func scale() {
        func scale(isDragging: Bool, drawsGlass: Bool = false, motion: Theme.MotionStyle = .standard) -> CGFloat {
            SliderThumbLook.scale(isDragging: isDragging, draggingScale: 1.3, drawsGlass: drawsGlass, motion: motion)
        }
        #expect(scale(isDragging: true) == 1.3)
        #expect(scale(isDragging: false) == 1)
        #expect(scale(isDragging: true, drawsGlass: true) == 1)
        #expect(scale(isDragging: true, motion: .reduced) == 1)
    }

    @Test("A thumb grows by 1.15 while dragged unless its slider says otherwise")
    func standardScale() {
        #expect(SliderMetrics.draggingScale == 1.15)
    }
}
