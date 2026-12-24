import NamusKitUITesting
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

/// A mark over several choices while only some are chosen, such as "Select all" over a list: mixed, a dash in the
/// filled mark.
struct SelectionMarkMixedTests {
    @Test("Mixed is a dash in the filled mark, in each style, so it differs from on and from off by shape")
    func symbols() {
        #expect(SelectionMarkLook.symbol(.multiple, selection: .mixed) == "minus.square.fill")
        #expect(SelectionMarkLook.symbol(.single, selection: .mixed) == "minus.circle.fill")
        for style in SelectionMark.Style.allCases {
            let symbols = SelectionMark.Selection.allCases.map { SelectionMarkLook.symbol(style, selection: $0) }
            #expect(Set(symbols).count == SelectionMark.Selection.allCases.count, "\(style)")
            #expect(SelectionMarkLook.symbol(style, selection: .selected)
                == SelectionMarkLook.symbol(style, isSelected: true))
            #expect(SelectionMarkLook.symbol(style, selection: .unselected)
                == SelectionMarkLook.symbol(style, isSelected: false))
        }
    }

    @Test("A mixed mark is filled, as a selected one is, so it takes the accent; a mark made from a Bool is on or off")
    func filled() {
        #expect(SelectionMark.Selection.mixed.isFilled)
        #expect(SelectionMark.Selection.selected.isFilled)
        #expect(!SelectionMark.Selection.unselected.isFilled)
        #expect(SelectionMark.Selection(isSelected: true) == .selected)
        #expect(SelectionMark.Selection(isSelected: false) == .unselected)
    }

    @Test("Drawn, a mixed mark is in the accent, and its dash differs from the check")
    @MainActor
    func drawn() throws {
        let accent = Theme.solid.palette(for: .light).accent.text
        func accentPixels(_ selection: SelectionMark.Selection) throws -> Int {
            let mark = SelectionMark(selection, style: .multiple)
                .padding(4)
                .theme(.solid)
                .environment(\.colorScheme, .light)
            let pixels = try #require(OffscreenDrawing.image(of: mark, scale: 2).flatMap(Pixels.init))
            return pixels.count(of: accent, inColumns: 0..<pixels.width)
        }
        let mixed = try accentPixels(.mixed)
        #expect(mixed > 0)
        #expect(mixed != (try accentPixels(.selected)), "a dash, not a check")
        #expect(try accentPixels(.unselected) == 0)
    }

    /// SelectionMark wrote the rule out by itself, as the organisms branches edited it, until they merged.
    @Test("It swaps its symbols through the theme's motion, which fades them where motion is reduced")
    func swapsThroughTheOwner() throws {
        #expect(try ContentTransitionSources.swapsThroughTheOwner("Atoms/Marks/SelectionMark.swift"))
    }
}
