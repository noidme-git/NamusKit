import Testing
@testable import NamusKitUI

struct FieldOutlineTests {
    @Test("An invalid field shows as invalid even while it's focused")
    func state() {
        #expect(FieldOutline(isFocused: false, isInvalid: false) == .idle)
        #expect(FieldOutline(isFocused: true, isInvalid: false) == .focused)
        #expect(FieldOutline(isFocused: false, isInvalid: true) == .invalid)
        #expect(FieldOutline(isFocused: true, isInvalid: true) == .invalid)
    }

    @Test("At rest the outline is a hairline; focused or invalid it's wider")
    func widths() {
        #expect(FieldOutline.idle.lineWidth == 1)
        #expect(FieldOutline.focused.lineWidth == 2)
        #expect(FieldOutline.invalid.lineWidth == 2)
    }

    @Test("The outline is the palette's control edge at rest, the accent when focused and danger when invalid")
    func colours() {
        let palette = Theme.standard.palette(for: .light)
        #expect(FieldOutline.idle.color(in: palette) == palette.outline)
        #expect(FieldOutline.focused.color(in: palette) == palette.accent.text)
        #expect(FieldOutline.invalid.color(in: palette) == palette.danger.text)
    }

    /// A field at rest is found by its edge, so the edge needs WCAG 1.4.11's 3:1 too; the separator read 1.71:1.
    @Test("Every outline, at rest too, stands out from the field and what's around it", arguments: Appearance.allCases)
    func outlinesStandOut(appearance: Appearance) {
        let palette = Theme.standard.palette(for: appearance)
        for outline in [FieldOutline.idle, .focused, .invalid] {
            for background in [palette.fill, palette.background, palette.groupedBackground, palette.surface] {
                let ratio = outline.color(in: palette).contrastRatio(with: background)
                #expect(ContrastRequirement.nonText.isMet(by: ratio), "\(outline) on \(background) in \(appearance)")
            }
        }
    }
}
