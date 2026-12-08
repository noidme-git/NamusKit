import Testing
@testable import NamusKitUI

struct FieldOutlineTests {
    @Test("An invalid field shows as invalid even while it's focused", arguments: [
        (false, false, FieldOutline.idle), (true, false, .focused), (false, true, .invalid), (true, true, .invalid),
    ] as [(Bool, Bool, FieldOutline)])
    func state(isFocused: Bool, isInvalid: Bool, outline: FieldOutline) {
        #expect(FieldOutline(isFocused: isFocused, isInvalid: isInvalid) == outline)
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
                #expect(ContrastRequirement.nonText.isMet(by: outline.color(in: palette).contrastRatio(with: background)))
            }
        }
    }
}
