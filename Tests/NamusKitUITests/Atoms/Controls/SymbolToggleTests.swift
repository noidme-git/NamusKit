import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

struct SymbolToggleTests {
    @Test("On, the symbol is the tone's text colour; off, the icon colour; disabled, the kit's disabled colour",
          arguments: Tone.allCases)
    func colours(tone: Tone) {
        let palette = Theme.glass.palette(for: .light)
        #expect(SymbolToggleLook.color(isOn: true, isEnabled: true, tone: tone, in: palette) == palette[tone].text)
        #expect(SymbolToggleLook.color(isOn: false, isEnabled: true, tone: tone, in: palette) == palette.icon)
        for isOn in [true, false] {
            let disabled = SymbolToggleLook.color(isOn: isOn, isEnabled: false, tone: tone, in: palette)
            #expect(disabled == palette.secondaryText)
        }
    }

    @Test("On or off, enabled or not, the symbol shows on every surface, for every brand and appearance")
    func symbolShows() {
        for testCase in ContrastCases.cases {
            for tone in Tone.allCases {
                for (isOn, isEnabled) in [(true, true), (false, true), (true, false)] {
                    let colour = SymbolToggleLook.color(
                        isOn: isOn,
                        isEnabled: isEnabled,
                        tone: tone,
                        in: testCase.palette
                    )
                    for surface in testCase.surfaces {
                        let ratio = colour.contrastRatio(with: surface)
                        #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), \(tone), on: \(isOn): \(ratio)")
                    }
                }
            }
        }
    }

    @Test("A tap writes the value it turns to, at info, under the symbol toggle's category, then turns it over",
          arguments: [false, true])
    @MainActor
    func toggle(wasOn: Bool) {
        let sink = InMemoryLogSink()
        let value = SymbolToggleValue(isOn: wasOn)
        let isOn = Binding(get: { value.isOn }, set: { value.isOn = $0 })
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        SymbolToggle.toggle(isOn, events: SymbolToggleEvents(log: log))
        #expect(value.isOn == !wasOn)
        #expect(sink.entries.map { "\($0.category) \($0.level) \($0.message)" } == [
            "ui.symbol-toggle info toggled isOn=\(!wasOn)"
        ])
    }
}

/// Where a test keeps a toggle's value.
@MainActor
private final class SymbolToggleValue {
    var isOn: Bool

    init(isOn: Bool) {
        self.isOn = isOn
    }
}
