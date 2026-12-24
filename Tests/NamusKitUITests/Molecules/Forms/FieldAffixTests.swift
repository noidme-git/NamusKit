import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The words beside a field's typed digits: their look from the form field's tokens, their colour while the field is
/// disabled, the size they keep, and VoiceOver skipping them.
@MainActor
struct FieldAffixTests {
    @Test("By default an affix is the digits' size in the quieter colour; a role the app sets draws it in that role")
    func look() {
        #expect(FormFieldTokens().resolvedAffixLook == TextLook(.body, coloring: .secondary))
        let caption = FormFieldTokens(affixTextRole: .caption)
        #expect(caption.resolvedAffixLook == TextLook(.caption))
        let merged = FormFieldTokens(labelTextRole: .secondary).overridden(by: caption)
        #expect(merged.affixTextRole == .caption, "the nearer layer's role")
        #expect(merged.labelTextRole == .secondary, "the other values stay")
        #expect(caption.overridden(by: FormFieldTokens()).affixTextRole == .caption, "an override without one keeps it")
        #expect(Theme.Components().names(differingFrom: Theme.Components(formField: caption)) == ["formField"])
    }

    /// The default look is already in the quieter colour the disabled one is, so the app's body role shows the change.
    @Test("Disabled, an affix is drawn in the theme's disabled colour; enabled, in its look's")
    func disabledColour() throws {
        let palette = Theme.Family.solid.theme.palette(for: .light)
        func drawn(isEnabled: Bool) throws -> Pixels {
            let affix = FieldAffix(Text(verbatim: "sq ft"))
                .disabled(!isEnabled)
                .componentTokens(\.formField, FormFieldTokens(affixTextRole: .body))
            return try ComponentDirection.draw(affix, in: .solid, direction: .leftToRight)
        }
        func ink(_ colour: SRGBColor, in pixels: Pixels) -> Int {
            pixels.count(of: colour, inColumns: 0..<pixels.width)
        }
        let disabledColour = SurfaceContent.disabled.text(in: palette)
        try #require(disabledColour != palette.primaryText, "the two colours tell the states apart")
        let enabled = try drawn(isEnabled: true)
        let disabled = try drawn(isEnabled: false)
        #expect(ink(palette.primaryText, in: enabled) > 0, "the body role's colour")
        #expect(ink(palette.primaryText, in: disabled) == 0, "none in the body role's colour")
        #expect(ink(disabledColour, in: disabled) > ink(disabledColour, in: enabled), "the disabled colour")
    }

    /// Offered less room than its words take, a unit wrapped onto two lines or shortened, so it no longer sat on the
    /// digits' one baseline beside them.
    @Test("An affix keeps the size its words take on one line, however narrow the space it's offered")
    func keepsItsSize() throws {
        func size(offered width: CGFloat?) throws -> CGSize {
            let measured = MeasuredSize()
            let affix = FieldAffix(Text(verbatim: "sq ft"))
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { size in
                    measured.size = size
                }
                .frame(width: width)
                .theme(.solid)
            _ = ImageRenderer(content: affix).cgImage
            return try #require(measured.size)
        }
        let ideal = try size(offered: nil)
        #expect(ideal.width > 4)
        #expect(try size(offered: 4) == ideal)
    }

    @Test("VoiceOver skips an affix: the field's own reading names the unit or the code")
    func skippedByVoiceOver() {
        let applied = AppliedAccessibilityReading.values(in: FieldAffix(Text(verbatim: "₹")))
        #expect(applied == [.hidden])
    }
}

/// The size a view last took, as it laid out.
private final class MeasuredSize {
    var size: CGSize?
}
