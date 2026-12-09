import SwiftUI
import Testing
@testable import NamusKitUI

/// Every state the kit's atoms show by colour shows another way too: by a shape, a symbol, a dash or an outline, always
/// or where Differentiate Without Color asks for it (WCAG 1.4.1, Use of Color).
struct DifferentiateWithoutColorTests {
    @Test("The resolved theme knows when states must show by more than colour")
    func setting() {
        let settings = AccessibilityPreferences(differentiatesWithoutColor: true)
        let resolved = ResolvedTheme(theme: .glass, settings: settings)
        #expect(resolved.differentiatesWithoutColor)
        #expect(!ResolvedTheme(theme: .glass, settings: .standard).differentiatesWithoutColor)
    }

    @Test("An active dot is filled and an inactive one a ring", arguments: Tone.allCases)
    func indicatorDot(tone: Tone) {
        let palette = Theme.glass.palette(for: .light)
        let active = IndicatorDotLook(isActive: true, tone: tone, in: palette)
        let inactive = IndicatorDotLook(isActive: false, tone: tone, in: palette)
        #expect(active.fill != nil && active.ring == nil)
        #expect(inactive.fill == nil && inactive.ring != nil)
    }

    @Test("A line to a step not reached yet is dashed; one to a step reached or failed is solid")
    func stepConnector() {
        let palette = Theme.glass.palette(for: .light)
        #expect(StepConnectorLook(leadingTo: .upcoming, in: palette).isDashed)
        for status in [ProgressStep.Status.current, .complete, .failed] {
            #expect(!StepConnectorLook(leadingTo: status, in: palette).isDashed)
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

    @Test("A selection mark's states are different symbols", arguments: SelectionMark.Style.allCases)
    func selectionMark(style: SelectionMark.Style) {
        #expect(SelectionMarkLook.symbol(style, isSelected: true) != SelectionMarkLook.symbol(style, isSelected: false))
    }

    @Test("A selected chip leads with a checkmark, and a symbol toggle is filled while it's on")
    func selection() {
        #expect(ChipLook(isSelected: true).symbol(nil) == ChipLook.selectionSymbol)
        #expect(SymbolToggleLook.variant(isOn: true) == .fill)
        #expect(SymbolToggleLook.variant(isOn: false) == SymbolVariants.none)
    }

    /// The last hour of a countdown was only the warning's colour.
    @Test("With the setting on, a countdown ending soon leads with an hourglass; otherwise no phase shows a symbol")
    func countdown() {
        #expect(CountdownPhase.endingSoon.symbol(differentiatesWithoutColor: true) != nil)
        for phase in CountdownPhase.allCases {
            #expect(phase.symbol(differentiatesWithoutColor: false) == nil)
            if phase != .endingSoon {
                #expect(phase.symbol(differentiatesWithoutColor: true) == nil, "\(phase)")
            }
        }
    }

    /// A focused field's edge and an invalid one's are the same width, so they differed only in colour.
    @Test("With the setting on, an invalid field shows an exclamation mark; a valid one, or any without it, doesn't")
    func field() {
        #expect(FieldLook.symbol(isInvalid: true, differentiatesWithoutColor: true) != nil)
        #expect(FieldLook.symbol(isInvalid: false, differentiatesWithoutColor: true) == nil)
        #expect(FieldLook.symbol(isInvalid: true, differentiatesWithoutColor: false) == nil)
    }

    @Test(
        "With the setting on, a selected surface is outlined in its tone, and a highlighted one in its tint",
        arguments: ThemeFamily.allCases
    )
    func outlines(family: ThemeFamily) {
        let settings = AccessibilityPreferences(differentiatesWithoutColor: true)
        let palette = family.theme.palette(for: .dark)
        let highlighted = SurfaceRequest(role: .chip, tint: .warning, isHighlighted: true)
        let look = SurfaceLook(highlighted, in: family.theme, appearance: .dark, settings: settings)
        #expect(look.edge?.color == palette.warning.text)
        let selected = SurfaceLook(
            SurfaceRequest(role: .chip, isSelected: true),
            in: family.theme,
            appearance: .dark,
            settings: settings
        )
        #expect(selected.edge?.color == palette.accent.text)
    }

    @Test("Selection wins over a highlight, and focus and invalidity over both")
    func edgeOrder() {
        #expect(SurfaceEdge(isSelected: true, isFocused: false, isInvalid: false, isHighlighted: true) == .selected)
        #expect(SurfaceEdge(isSelected: false, isFocused: false, isInvalid: false, isHighlighted: true) == .highlighted)
        #expect(SurfaceEdge(isSelected: true, isFocused: true, isInvalid: false, isHighlighted: true) == .focused)
        #expect(SurfaceEdge(isSelected: true, isFocused: true, isInvalid: true, isHighlighted: true) == .invalid)
        #expect(SurfaceEdge(isSelected: false, isFocused: false, isInvalid: false) == .resting)
    }
}
