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

    @Test("A mark is the accent's text colour while selected, the outline while not, and the separator while disabled")
    func colours() {
        let palette = Theme.glass.palette(for: .dark)
        #expect(SelectionMarkLook.color(isSelected: true, isEnabled: true, in: palette) == palette.accent.text)
        #expect(SelectionMarkLook.color(isSelected: false, isEnabled: true, in: palette) == palette.outline)
        #expect(SelectionMarkLook.color(isSelected: true, isEnabled: false, in: palette) == palette.separator)
        #expect(SelectionMarkLook.color(isSelected: false, isEnabled: false, in: palette) == palette.separator)
    }

    @Test("An enabled mark shows on every surface, selected or not, for every brand and appearance")
    func marksShow() {
        for testCase in MarkContrast.cases {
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
