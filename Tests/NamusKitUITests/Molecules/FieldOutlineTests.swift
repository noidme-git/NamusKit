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

    @Test("The outline is the separator at rest, the accent when focused and danger when invalid")
    func colours() {
        let palette = Theme.standard.palette(for: .light)
        #expect(FieldOutline.idle.color(in: palette) == palette.separator)
        #expect(FieldOutline.focused.color(in: palette) == palette.accent.text)
        #expect(FieldOutline.invalid.color(in: palette) == palette.danger.text)
    }

    @Test("A focused or invalid outline stands out from the field and what's around it", arguments: Appearance.allCases)
    func outlinesStandOut(appearance: Appearance) {
        let palette = Theme.standard.palette(for: appearance)
        for outline in [FieldOutline.focused, .invalid] {
            for background in [palette.fill, palette.background, palette.groupedBackground, palette.surface] {
                let ratio = outline.color(in: palette).contrastRatio(with: background)
                #expect(ContrastRequirement.nonText.isMet(by: ratio), "\(outline) on \(background) in \(appearance)")
            }
        }
    }
}
