import SwiftUI
import Testing
@testable import NamusKitUI

struct SelectionMarkTests {
    @Test("One choice is a radio button and several a checkbox: empty while unselected, filled while selected")
    func symbols() {
        #expect(SelectionMarkLook.symbol(.single, isSelected: false) == "circle")
        #expect(SelectionMarkLook.symbol(.single, isSelected: true) == "largecircle.fill.circle")
        #expect(SelectionMarkLook.symbol(.multiple, isSelected: false) == "square")
        #expect(SelectionMarkLook.symbol(.multiple, isSelected: true) == "checkmark.square.fill")
    }

    @Test("Selection shows by shape as well as colour: each style's two symbols differ",
          arguments: SelectionMark.Style.allCases)
    func shapeDiffers(style: SelectionMark.Style) {
        #expect(SelectionMarkLook.symbol(style, isSelected: true) != SelectionMarkLook.symbol(style, isSelected: false))
    }

    @Test("A mark is the accent's text colour while selected, the outline while not, and disabled as buttons are")
    func colours() {
        let palette = Theme.glass.palette(for: .dark)
        let disabledButton = ButtonColors.colors(.borderless, tone: .accent, isEnabled: false, in: palette).label
        #expect(SelectionMarkLook.color(isSelected: true, isEnabled: true, in: palette) == palette.accent.text)
        #expect(SelectionMarkLook.color(isSelected: false, isEnabled: true, in: palette) == palette.outline)
        #expect(SelectionMarkLook.color(isSelected: true, isEnabled: false, in: palette) == disabledButton)
        #expect(SelectionMarkLook.color(isSelected: false, isEnabled: false, in: palette) == disabledButton)
    }

    /// The separator, which disabled marks used to take, is often near 1.2:1, which hid a disabled selected choice.
    @Test("A disabled mark still shows on every surface, selected or not, for every brand and appearance")
    func disabledMarksShow() {
        for testCase in ContrastCases.cases {
            for isSelected in [true, false] {
                let colour = SelectionMarkLook.color(isSelected: isSelected, isEnabled: false, in: testCase.palette)
                for surface in testCase.surfaces {
                    let ratio = colour.contrastRatio(with: surface)
                    #expect(
                        testCase.nonText.isMet(by: ratio),
                        "\(testCase.name), selected: \(isSelected), on \(surface): \(ratio)"
                    )
                }
            }
        }
    }

    @Test("An enabled mark shows on every surface, selected or not, for every brand and appearance")
    func marksShow() {
        for testCase in ContrastCases.cases {
            for isSelected in [true, false] {
                let colour = SelectionMarkLook.color(isSelected: isSelected, isEnabled: true, in: testCase.palette)
                for surface in testCase.surfaces {
                    let ratio = colour.contrastRatio(with: surface)
                    #expect(
                        testCase.nonText.isMet(by: ratio),
                        "\(testCase.name), selected: \(isSelected), on \(surface): \(ratio)"
                    )
                }
            }
        }
    }
}

struct SelectionMarkAccessibilityTests {
    @Test("VoiceOver skips it, since the row it marks is read as selected")
    func hidden() {
        #expect(SelectionMark.accessibility.isHidden)
        #expect(!SelectionMark.accessibility.isControl)
    }
}
