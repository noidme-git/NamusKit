import NamusKitUITesting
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

    @Test("VoiceOver reads the name and the line under it as one element, which a long press shows large")
    func accessibility() {
        let hint = Text(verbatim: "Shows contact info")
        let still = PersonTitleLook.accessibility(name: "Asha", hint: hint, isTappable: false)
        #expect(still.element == .combined)
        #expect(still.showsLargeContentViewer)
        #expect(still.hint == nil, "a title that only shows says nothing of a tap")
        #expect(still.activation == nil)
        let drawn = AppliedAccessibilityReading.values(in: PersonTitle("Asha", presence: .online))
        #expect(drawn.contains(still))
    }

    @Test("With an action it's one button, read with the app's hint, that Voice Control knows by the name alone")
    func button() {
        let hint = Text(verbatim: "Shows contact info")
        let reading = PersonTitleLook.accessibility(name: "Asha", hint: hint, isTappable: true)
        let words = AccessibilityWords(reading)
        #expect(words.hint == "Shows contact info")
        #expect(words.inputLabels == ["Asha"], "the line changes; the name Voice Control shows doesn't")
        let drawn = AppliedAccessibilityReading.values(
            in: PersonTitle("Asha", presence: .composing(.text), accessibilityHint: hint) {}
        )
        #expect(drawn.contains(reading))
        let structures = drawn.map(AccessibilityStructure.init)
        #expect(structures.contains(AccessibilityStructure(ButtonChromeLook.labelAccessibility)))
        let noHint = PersonTitleLook.accessibility(name: "Asha", hint: nil, isTappable: true)
        #expect(AppliedAccessibilityReading.values(in: PersonTitle("Asha", presence: .online) {}).contains(noHint))
    }

    @Test("Activating the drawn title runs the app's action, written at info without the name")
    func tap() throws {
        let log = ComponentLog()
        var opened = 0
        try DrawnAccessibility(PersonTitle("Asha", presence: .online) { opened += 1 }.log(log.log)).activate()
        #expect(opened == 1)
        #expect(log.written == [Written(.info, "tapped")])
    }

    @Test("A bar doesn't grow with the text: at the accessibility sizes the title stays as at the largest standard one")
    func barSize() throws {
        #expect(PersonTitleLook.largestTextSize == .xxxLarge, "the largest of the standard sizes")
        #expect(PersonTitleLook.accessibility(name: "Asha", hint: nil, isTappable: true).showsLargeContentViewer)
        // Text follows Dynamic Type on iOS, where these drawings show the title held at that size; the Mac draws text
        // at one size whatever the setting, so there they show only that it stays inside its frame.
        func height(_ textSize: DynamicTypeSize) throws -> Int {
            let title = PersonTitle("Asha Rao", presence: .composing(.audio)) {}
            return try ComponentScripts.expectInside(title, textSize: textSize, width: 260).frame.height
        }
        let largest = try height(PersonTitleLook.largestTextSize)
        #expect(try height(.accessibility1) == largest)
        #expect(try height(.accessibility5) == largest)
    }

    @Test(
        "A name and a line too long for the bar keep a line each, cut short",
        arguments: [DynamicTypeSize.large, .accessibility5]
    )
    func lineEach(textSize: DynamicTypeSize) throws {
        func height(words: Int) throws -> Int {
            let words = Array(repeating: "Asha", count: words).joined(separator: " ")
            let title = PersonTitle(words, subtitle: Text(verbatim: words)) {}
            return try ComponentScripts.expectInside(title, textSize: textSize, width: 260).frame.height
        }
        #expect(try height(words: 40) == height(words: 1))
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
        "A name and the app's line in each script draw inside the title on a narrow phone, a line each",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        func height(_ line: String) throws -> Int {
            let title = PersonTitle(sample.name, subtitle: Text(verbatim: line)) {}
            return try ComponentScripts.expectInside(title, textSize: textSize, width: ComponentScripts.narrowWidth)
                .frame.height
        }
        // A line in the same script a word long draws as tall as one, so the whole label kept to a line does too.
        let word = try #require(sample.label.split(separator: " ").first.map(String.init))
        #expect(try height(sample.label) == height(word))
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

/// The marks after the person's name: what was checked and one status, kept on the name's line.
extension PersonTitleTests {
    static let topRated = Highlight(Text(verbatim: "Top rated"), systemImage: "star.fill")

    @Test("It draws the checks and the status after the name, read as one part, and the title reads as before")
    func marks() {
        let title = PersonTitle("Asha Rao", verifications: [.phone, .identity], highlight: Self.topRated) {}
        let drawn = AppliedAccessibilityReading.values(in: title)
        #expect(drawn.contains(NameMarksLook.accessibility([.phone, .identity], highlight: Self.topRated)))
        #expect(drawn.contains(PersonTitleLook.accessibility(name: "Asha Rao", hint: nil, isTappable: true)))
    }

    @Test(
        "A long name with two checks and a status stays on one line, inside the bar, as tall as without them",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func marksStayOnOneLine(family: Theme.Family, direction: LayoutDirection) throws {
        let name = String(repeating: "Asha Rao ", count: 7)
        let marked = PersonTitle(name, verifications: [.phone, .identity], highlight: Self.topRated) {}
        try ComponentDirection.expectDraws(marked, width: 260, height: 44, family: family, direction: direction)
        func height(_ title: PersonTitle) throws -> Int {
            try ComponentScripts.expectInside(title, textSize: .large, width: 260).frame.height
        }
        #expect(try height(marked) == height(PersonTitle(name) {}))
    }
}
