import NamusKitCore
import Testing
@testable import NamusKitUI

struct FieldSurfaceTests {
    /// The edge of a field in the glass theme, in `appearance`.
    static func edge(
        isFocused: Bool = false,
        isInvalid: Bool = false,
        in appearance: Appearance = .light
    ) -> SurfaceLook<SRGBColor>.Edge? {
        let request = SurfaceRequest(role: .field, isFocused: isFocused, isInvalid: isInvalid, isInteractive: true)
        return SurfaceLook(request, in: Theme.glass, appearance: appearance).edge
    }

    @Test("An invalid field shows as invalid even while it's focused")
    func state() {
        #expect(SurfaceEdge(isSelected: false, isFocused: false, isInvalid: false) == .resting)
        #expect(SurfaceEdge(isSelected: false, isFocused: true, isInvalid: false) == .focused)
        #expect(SurfaceEdge(isSelected: false, isFocused: false, isInvalid: true) == .invalid)
        #expect(SurfaceEdge(isSelected: true, isFocused: true, isInvalid: true) == .invalid)
        #expect(SurfaceEdge(isSelected: true, isFocused: true, isInvalid: false) == .focused)
    }

    @Test("At rest the edge is thin; focused or invalid it's thick")
    func widths() {
        #expect(Self.edge()?.width == .thin)
        #expect(Self.edge(isFocused: true)?.width == .thick)
        #expect(Self.edge(isInvalid: true)?.width == .thick)
    }

    @Test("The edge is the palette's control edge at rest, the accent when focused and danger when invalid")
    func colours() {
        let palette = Theme.glass.palette(for: .light)
        #expect(Self.edge()?.color == palette.outline)
        #expect(Self.edge(isFocused: true)?.color == palette.accent.text)
        #expect(Self.edge(isInvalid: true)?.color == palette.danger.text)
        #expect(Self.edge(isFocused: true, isInvalid: true)?.color == palette.danger.text)
    }

    /// A field at rest is found by its edge, so the edge needs WCAG 1.4.11's 3:1 too; the separator read 1.71:1.
    @Test("Every edge, at rest too, stands out from the field and what's around it", arguments: Appearance.allCases)
    func edgesStandOut(appearance: Appearance) {
        let palette = Theme.glass.palette(for: appearance)
        for (isFocused, isInvalid) in [(false, false), (true, false), (false, true)] {
            let edge = Self.edge(isFocused: isFocused, isInvalid: isInvalid, in: appearance)
            for background in [palette.fill, palette.background, palette.groupedBackground, palette.surface] {
                let ratio = (edge?.color ?? background).contrastRatio(with: background)
                let state = "focused: \(isFocused), invalid: \(isInvalid) on \(background) in \(appearance)"
                #expect(ContrastRequirement.nonText.isMet(by: ratio), "\(state)")
            }
        }
    }

    @Test("Every built-in theme marks a field's edge at rest, so people can find it", arguments: Theme.Family.allCases)
    func everyThemeHasAFieldEdge(family: Theme.Family) {
        let request = SurfaceRequest(role: .field, isInteractive: true)
        let edge = SurfaceLook(request, in: family.theme, appearance: .light).edge
        #expect((edge?.width ?? Theme.BorderWidth.none) >= .thin)
        #expect(edge?.color == family.theme.palette(for: .light).outline)
    }

    @Test(
        "A field that turns or shows up invalid writes a warning, one valid again a debug entry, a valid one nothing",
        arguments: [
            ValidityChange(wasInvalid: false, isInvalid: false, written: []),
            ValidityChange(wasInvalid: false, isInvalid: true, written: ["warning invalid"]),
            ValidityChange(wasInvalid: true, isInvalid: true, written: ["warning invalid"]),
            ValidityChange(wasInvalid: true, isInvalid: false, written: ["debug valid"])
        ]
    )
    func validityLogs(change: ValidityChange) {
        let sink = InMemoryLogSink()
        FieldEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
            .validityChanged(from: change.wasInvalid, to: change.isInvalid)
        #expect(sink.entries.map { "\($0.level) \($0.message)" } == change.written)
    }
}

/// A field's validity before and after a change (the same when it appears), and the entries it must write.
struct ValidityChange: Sendable {
    let wasInvalid: Bool
    let isInvalid: Bool
    let written: [String]
}
