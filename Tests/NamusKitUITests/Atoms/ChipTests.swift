import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

struct ChipTests {
    /// The selected chip's surface read 1.08:1 (light) and 1.02:1 (dark) against an unselected one: colour alone, which
    /// WCAG 1.4.1 rules out. The checkmark is the cue that isn't colour.
    @Test("A selected chip leads with a checkmark, in place of its own symbol")
    func selectionSymbol() {
        #expect(ChipLook.symbol(nil, isSelected: false) == nil)
        #expect(ChipLook.symbol("paintbrush", isSelected: false) == "paintbrush")
        #expect(ChipLook.symbol(nil, isSelected: true) == "checkmark")
        #expect(ChipLook.symbol("paintbrush", isSelected: true) == "checkmark")
    }

    @Test("A glass theme's chip is the accent's surface and text while selected, else the neutral fill and text")
    func colours() {
        let palette = Theme.glass.palette(for: .light)
        let selected = SurfaceLook(SurfaceRequest(role: .chip, isSelected: true), in: Theme.glass, appearance: .light)
        #expect(selected.fill == .color(palette.accent.surface))
        #expect(selected.foreground == .palette(palette.accent.text))
        let unselected = SurfaceLook(SurfaceRequest(role: .chip), in: Theme.glass, appearance: .light)
        #expect(unselected.fill == .color(palette.fill))
        #expect(unselected.foreground == .palette(palette.primaryText))
    }

    @Test("A tap on a chip toggle writes the value it turns to, at info, then turns it over", arguments: [false, true])
    @MainActor
    func toggle(wasOn: Bool) {
        let sink = InMemoryLogSink()
        let value = ToggleValue(isOn: wasOn)
        let isOn = Binding(get: { value.isOn }, set: { value.isOn = $0 })
        ChipToggle.toggle(isOn, events: ChipToggleEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug)))
        #expect(value.isOn == !wasOn)
        #expect(sink.entries.map { "\($0.level) \($0.message)" } == ["info toggled isOn=\(!wasOn)"])
    }

    @Test("Selected or not, a chip's words read on its surface", arguments: Appearance.allCases)
    func wordsRead(appearance: Appearance) {
        let requirement: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        for brand in [Brand.standard, Brand(accent: 0xFFD60A, tintsSurfaces: true)] {
            let theme = Theme(brand: brand)
            for isSelected in [false, true] {
                let request = SurfaceRequest(role: .chip, isSelected: isSelected)
                let look = SurfaceLook(request, in: theme, appearance: appearance)
                guard case .color(let fill)? = look.fill, case .palette(let content) = look.foreground else {
                    Issue.record("A chip on a solid surface draws a fill and a palette colour")
                    continue
                }
                let ratio = content.contrastRatio(with: fill)
                #expect(requirement.isMet(by: ratio), "\(brand.accent), selected: \(isSelected): \(ratio)")
            }
        }
    }
}

/// Where a test keeps a toggle's value.
@MainActor
private final class ToggleValue {
    var isOn: Bool

    init(isOn: Bool) {
        self.isOn = isOn
    }
}
