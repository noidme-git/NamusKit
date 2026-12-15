import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PersonTitleTests {
    /// Monday, 30 November 2026, 00:53 UTC.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    static let members = Text(verbatim: "Asha, Ravi, You")

    @Test("The line under the name: what they compose first, then the app's words, then whether they're around")
    func line() {
        #expect(PersonTitleLook.line(presence: .composing(.audio), subtitle: Self.members) == .composing(.audio))
        #expect(PersonTitleLook.line(presence: .online, subtitle: Self.members) == .subtitle(Self.members))
        #expect(PersonTitleLook.line(presence: .online, subtitle: nil) == .online)
        #expect(PersonTitleLook.line(presence: .recentlyActive, subtitle: nil) == .recentlyActive)
        #expect(PersonTitleLook.line(presence: .lastSeen(Self.moment), subtitle: nil) == .lastSeen(Self.moment))
        #expect(PersonTitleLook.line(presence: .hidden, subtitle: nil) == nil, "nothing to say, no line")
    }

    @Test("Whether someone is around reads in the kit's words")
    func words() {
        func english(_ line: PersonTitleLook.Line) -> String? {
            PersonTitleLook.kitWords(of: line).map { String(localized: $0) }
        }
        #expect(english(.online) == "Online")
        #expect(english(.recentlyActive) == "Active today")
        #expect(english(.composing(.text)) == "typing…")
        #expect(english(.composing(.audio)) == "recording audio…")
        #expect(english(.composing(.media)) == "sending a photo or file…")
        #expect(english(.subtitle(Self.members)) == nil, "the app's own words")
        #expect(english(.lastSeen(Self.moment)) == nil, "a timestamp's words")
    }

    @Test("VoiceOver reads the name and the line under it as one element; with an action it's one button")
    func accessibility() {
        #expect(PersonTitleLook.accessibility.element == .combined)
        let still = AppliedAccessibilityReading.values(in: PersonTitle("Asha", presence: .online))
        #expect(still.contains(PersonTitleLook.accessibility))
        let tappable = AppliedAccessibilityReading.values(in: PersonTitle("Asha", presence: .online) {})
            .map(AccessibilityStructure.init)
        #expect(tappable.contains(AccessibilityStructure(ButtonChromeLook.labelAccessibility)))
        #expect(tappable.contains(AccessibilityStructure(PersonTitleLook.accessibility)))
    }

    @Test("A tap runs the app's action, written at info without the name")
    func tap() {
        let log = ComponentLog()
        var opened = 0
        _ = Stage(PersonTitle("Asha", presence: .online) { opened += 1 }.log(log.log))
        PersonTitleLook.tap(events: PersonTitleEvents(log: log.log)) { opened += 1 }
        #expect(opened == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped")])
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        for presence in [Presence.online, .lastSeen(Self.moment), .composing(.text), .hidden] {
            try ComponentDirection.expectDraws(
                PersonTitle("Asha Rao", presence: presence) {},
                width: 260,
                height: 60,
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "A name and the app's line in each script show whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.label, textSize: textSize) { subtitle in
            PersonTitle(sample.name, subtitle: subtitle) {}
        }
    }

    @Test("Its avatar's size and spacing come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = PersonTitleMetrics(PersonTitleTokens(), in: theme)
        #expect(standard.avatarSize == .small)
        #expect(standard.spacing == theme.spacing.small)
        let custom = PersonTitleMetrics(PersonTitleTokens(avatarSize: .medium, spacing: 6), in: theme)
        #expect(custom.avatarSize == .medium)
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
    }
}
