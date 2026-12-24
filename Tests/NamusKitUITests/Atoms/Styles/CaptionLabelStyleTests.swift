import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The caption label: its look in each tone, that it reads, and what VoiceOver reads.
@MainActor
struct CaptionLabelStyleTests {
    @Test("Without a tone it's the caption role; with one, caption type in the tone's text colour")
    func looks() {
        #expect(CaptionLabelStyle.look(tone: nil) == TextRole.caption.look)
        for tone in Tone.allCases {
            let look = CaptionLabelStyle.look(tone: tone)
            #expect(look.textStyle == .caption && look.coloring == .tone(tone))
        }
    }

    @Test("The words and icon read as text on every surface, and the quieter caption on both bubbles too",
          arguments: Theme.Family.allCases)
    func contrast(family: Theme.Family) throws {
        let theme = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        for appearance in Appearance.allCases {
            let palette = theme.palette(for: appearance)
            let increased = appearance.isIncreasedContrast || family == .highContrast
            let needed: ContrastRequirement = increased ? .enhancedText : .text
            let quiet = try #require(CaptionLabelStyle.look(tone: nil).color(in: palette))
            let bubbles = BubbleSurfaceTests.bubbles.flatMap {
                BubbleSurfaceTests.backgrounds($0, theme: theme, appearance: appearance)
            }
            for background in PersonColor.neutralSurfaces(of: palette) + bubbles {
                #expect(needed.isMet(by: quiet.contrastRatio(with: background)), "\(family), \(appearance)")
            }
            for tone in Tone.allCases {
                let toned = try #require(CaptionLabelStyle.look(tone: tone).color(in: palette))
                for background in PersonColor.neutralSurfaces(of: palette) + [palette[tone].surface] {
                    let ratio = toned.contrastRatio(with: background)
                    #expect(needed.isMet(by: ratio), "\(family), \(tone), \(appearance)")
                }
            }
        }
    }

    @Test(
        "A label with no icon draws its words from the leading edge, keeping no room for one",
        arguments: ComponentDirection.directions
    )
    func noIcon(direction: LayoutDirection) throws {
        func label(symbol: String?) -> some View {
            Label {
                ComponentDirection.probe(ComponentDirection.blue)
            } icon: {
                if let symbol {
                    Icon(systemImage: symbol)
                }
            }
            .labelStyle(.caption)
            .frame(width: 200, alignment: .leading)
        }
        let alone = try ComponentDirection.draw(
            ComponentDirection.probe(ComponentDirection.blue).textRole(.caption).frame(width: 200, alignment: .leading),
            in: .solid,
            direction: direction
        )
        let bare = try ComponentDirection.draw(label(symbol: nil), in: .solid, direction: direction)
        let words = try #require(alone.columnSpan(showing: ComponentDirection.blue))
        #expect(bare.columnSpan(showing: ComponentDirection.blue) == words, "where the words alone start")
        // With an icon, the words move over to make room for it.
        let iconned = try ComponentDirection.draw(label(symbol: "star"), in: .solid, direction: direction)
        #expect(iconned.columnSpan(showing: ComponentDirection.blue) != words)
    }

    @Test("VoiceOver reads the label as one element, its words, and skips the icon")
    func reading() {
        #expect(CaptionLabelStyle.accessibility == ViewAccessibility(element: .combined))
        #expect(CaptionLabelStyle.iconAccessibility == .hidden)
    }

    /// The test only built the shorthands, so it passed whatever tone they gave.
    @Test("The style's shorthands are the style, in its quieter colour or in the tone asked for")
    func shorthands() {
        #expect(CaptionLabelStyle.caption.tone == nil)
        for tone in Tone.allCases {
            #expect(CaptionLabelStyle.caption(tone: tone).tone == tone)
        }
    }
}
