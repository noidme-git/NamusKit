import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct StepMarkerTests {
    @Test("Upcoming and current steps show their number; complete and failed ones a checkmark or exclamation mark")
    func marks() {
        let palette = Theme.glass.palette(for: .light)
        #expect(StepMarkerLook(status: .upcoming, number: 3, in: palette).mark == .number(3))
        #expect(StepMarkerLook(status: .current, number: 2, in: palette).mark == .number(2))
        #expect(StepMarkerLook(status: .complete, number: 1, in: palette).mark == .checkmark)
        #expect(StepMarkerLook(status: .failed, number: 4, in: palette).mark == .exclamationMark)
    }

    @Test("Without a number, an upcoming step is an empty ring and a current one has a dot")
    func marksWithoutNumbers() {
        let palette = Theme.glass.palette(for: .light)
        #expect(StepMarkerLook(status: .upcoming, number: nil, in: palette).mark == StepMarkerMark.none)
        #expect(StepMarkerLook(status: .current, number: nil, in: palette).mark == .dot)
        #expect(StepMarkerLook(status: .complete, number: nil, in: palette).mark == .checkmark)
        #expect(StepMarkerLook(status: .failed, number: nil, in: palette).mark == .exclamationMark)
    }

    /// Current and complete steps share the accent's fill, so their marks must differ: the number, or the dot, against
    /// the checkmark. Upcoming steps are rings, the others filled.
    @Test("Every status shows by its shape or its mark, not by colour alone", arguments: [2, nil] as [Int?])
    func statusesDifferBeyondColour(number: Int?) {
        let palette = Theme.glass.palette(for: .light)
        let looks = ProgressStep.Status.allCases.map { StepMarkerLook(status: $0, number: number, in: palette) }
        let shapes = looks.map { "\($0.fill == nil ? "ring" : "filled") \($0.mark)" }
        #expect(Set(shapes).count == looks.count, "\(shapes)")
    }

    @Test("A filled step is its tone's fill with the content colour; an upcoming one a ring with secondary text")
    func colours() {
        let palette = Theme.glass.palette(for: .dark)
        for status in [ProgressStep.Status.current, .complete] {
            let look = StepMarkerLook(status: status, number: 1, in: palette)
            #expect(look.fill == palette.accent.fill)
            #expect(look.content == palette.accent.onFill)
            #expect(look.ring == nil)
        }
        let failed = StepMarkerLook(status: .failed, number: 1, in: palette)
        #expect(failed.fill == palette.danger.fill)
        #expect(failed.content == palette.danger.onFill)
        let upcoming = StepMarkerLook(status: .upcoming, number: 1, in: palette)
        #expect(upcoming.fill == nil)
        #expect(upcoming.ring == palette.icon)
        #expect(upcoming.content == palette.secondaryText)
    }

    @Test("Each marker's number or mark reads on its fill, or on every surface for a ring, for every brand")
    func marksRead() {
        for testCase in ContrastCases.cases {
            for status in ProgressStep.Status.allCases {
                let look = StepMarkerLook(status: status, number: 1, in: testCase.palette)
                for background in look.fill.map({ [$0] }) ?? testCase.surfaces {
                    let ratio = look.content.contrastRatio(with: background)
                    #expect(testCase.text.isMet(by: ratio), "\(testCase.name), \(status), on \(background): \(ratio)")
                }
                if let ring = look.ring {
                    for surface in testCase.surfaces {
                        let ratio = ring.contrastRatio(with: surface)
                        #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), ring on \(surface): \(ratio)")
                    }
                }
            }
        }
    }

    @Test("Each step's status shows by its mark or its fill, not its colour alone")
    func stepMarker() {
        let palette = Theme.glass.palette(for: .light)
        let shapes = [ProgressStep.Status.upcoming, .current, .complete, .failed].map { status in
            let look = StepMarkerLook(status: status, number: 2, in: palette)
            return "\(look.fill == nil ? "ring" : "filled") \(look.mark)"
        }
        #expect(Set(shapes).count == shapes.count)
    }
}

struct StepMarkerMetricsTests {
    /// The marker grew without a cap at the accessibility text sizes, past the line it sits on.
    @Test("A marker grows with the text, up to twice its size, and never shrinks", arguments: [
        (0.8, 24), (1, 24), (1.5, 36), (2, 48), (3.5, 48), (.nan, 24)
    ] as [(CGFloat, CGFloat)])
    func growth(textScale: CGFloat, diameter: CGFloat) {
        #expect(StepMarkerMetrics.diameter(StepMarkerTokens(), textScale: textScale) == diameter)
    }

    @Test("A step marker grows by the kit's rule for it: up to twice its size")
    func growthRule() {
        #expect(StepMarkerMetrics.growth == .twice)
    }

    /// The diameter was the kit's own 24 points: no theme or part of an app could change it.
    @Test("Its tokens' diameter grows with the text as the standard one does", arguments: [
        (1, 30), (1.5, 45), (3, 60)
    ] as [(CGFloat, CGFloat)])
    func tokens(textScale: CGFloat, diameter: CGFloat) {
        #expect(StepMarkerMetrics.diameter(StepMarkerTokens(diameter: 30), textScale: textScale) == diameter)
    }

    @Test("A diameter below 0, or not a number, never draws below 0", arguments: [-8, CGFloat.nan])
    func tokensFloor(token: CGFloat) {
        #expect(StepMarkerMetrics.diameter(StepMarkerTokens(diameter: token), textScale: 1) == 0)
    }

    @Test(
        "A marker is drawn 24 points across at every density, and as wide as its tokens say at every density",
        arguments: Theme.Density.allCases
    )
    @MainActor
    func drawnDiameter(density: Theme.Density) throws {
        func side(_ tokens: StepMarkerTokens) throws -> CGSize {
            var theme = Theme.solid
            theme.density = density
            let marker = StepMarker(status: .current, number: 2)
                .componentTokens(\.stepMarker, tokens)
                .theme(theme)
            let image = try #require(OffscreenDrawing.image(of: marker, scale: 1))
            return CGSize(width: image.width, height: image.height)
        }
        #expect(try side(StepMarkerTokens()) == CGSize(width: 24, height: 24))
        #expect(try side(StepMarkerTokens(diameter: 32)) == CGSize(width: 32, height: 32))
    }
}

struct StepMarkerAccessibilityTests {
    @Test("VoiceOver skips it, since the view laying out the steps reads each")
    func hidden() {
        #expect(StepMarker.accessibility.isHidden)
        #expect(!StepMarker.accessibility.isControl)
    }
}

struct StepMarkerMarkTests {
    @Test("A dot, a checkmark and an exclamation mark are symbols of their own; a number or nothing is none")
    func symbols() {
        #expect(StepMarkerMark.dot.systemImage == "circle.fill")
        #expect(StepMarkerMark.checkmark.systemImage == "checkmark")
        #expect(StepMarkerMark.exclamationMark.systemImage == "exclamationmark")
        #expect(StepMarkerMark.number(2).systemImage == nil)
        #expect(StepMarkerMark.none.systemImage == nil)
    }

    @Test("A number shrinks to fit the marker, never below half its size")
    func numberScale() {
        #expect(StepMarkerMetrics.minimumNumberScale > 0 && StepMarkerMetrics.minimumNumberScale < 1)
        #expect(SwipeStampMetrics.minimumTitleScale > 0 && SwipeStampMetrics.minimumTitleScale < 1)
    }
}
