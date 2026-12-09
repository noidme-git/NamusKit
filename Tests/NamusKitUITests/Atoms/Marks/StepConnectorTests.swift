import SwiftUI
import Testing
@testable import NamusKitUI

struct StepConnectorTests {
    @Test("A line to a reached step is the accent, solid; to a failed one danger, solid; to an upcoming one dashed")
    func looks() {
        let palette = Theme.glass.palette(for: .light)
        for status in [ProgressStep.Status.current, .complete] {
            let look = StepConnectorLook(leadingTo: status, in: palette)
            #expect(look.color == palette.accent.text)
            #expect(!look.isDashed)
        }
        let failed = StepConnectorLook(leadingTo: .failed, in: palette)
        #expect(failed.color == palette.danger.text)
        #expect(!failed.isDashed)
        let upcoming = StepConnectorLook(leadingTo: .upcoming, in: palette)
        #expect(upcoming.color == palette.icon)
        #expect(upcoming.isDashed)
    }

    @Test("A dashed line's dashes and gaps are twice its width; a solid line has none; both end flat")
    func strokes() {
        let palette = Theme.glass.palette(for: .light)
        let dashed = StepConnectorLook(leadingTo: .upcoming, in: palette).stroke(width: 2)
        #expect(dashed.lineWidth == 2)
        #expect(dashed.dash == [4, 4])
        #expect(dashed.lineCap == .butt)
        let solid = StepConnectorLook(leadingTo: .complete, in: palette).stroke(width: 1)
        #expect(solid.lineWidth == 1)
        #expect(solid.dash.isEmpty)
        #expect(solid.lineCap == .butt)
    }

    @Test("Every line shows on every surface, for every brand and appearance")
    func linesShow() {
        for testCase in ContrastCases.cases {
            for status in ProgressStep.Status.allCases {
                let colour = StepConnectorLook(leadingTo: status, in: testCase.palette).color
                for surface in testCase.surfaces {
                    let ratio = colour.contrastRatio(with: surface)
                    #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), \(status), on \(surface): \(ratio)")
                }
            }
        }
    }
}

struct StepConnectorAccessibilityTests {
    @Test("VoiceOver skips it, since the markers and their view read the steps")
    func hidden() {
        #expect(StepConnector.accessibility.isHidden)
        #expect(!StepConnector.accessibility.isControl)
    }
}
