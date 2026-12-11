import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SwipeActionBarTests {
    @Test("Pass and like, which decide, are the emphasized size; the rest the regular one, unless the tokens say")
    func sizes() {
        let standard = SwipeActionBarTokens()
        #expect(SwipeActionBarLook.controlSize(of: .pass, tokens: standard) == .large)
        #expect(SwipeActionBarLook.controlSize(of: .like, tokens: standard) == .large)
        #expect(SwipeActionBarLook.controlSize(of: .undo, tokens: standard) == .regular)
        let tokens = SwipeActionBarTokens(controlSize: .small, emphasizedControlSize: .extraLarge)
        #expect(SwipeActionBarLook.controlSize(of: .like, tokens: tokens) == .extraLarge)
        #expect(SwipeActionBarLook.controlSize(of: .highlight, tokens: tokens) == .small)
    }

    @Test("Each kind has the theme's tone for what it does: neutral to pass, success to like, warning to undo")
    func tones() {
        #expect(SwipeActionBarLook.tone(of: .pass) == nil)
        #expect(SwipeActionBarLook.tone(of: .like) == .success)
        #expect(SwipeActionBarLook.tone(of: .undo) == .warning)
        #expect(SwipeActionBarLook.tone(of: .highlight) == .accent)
        #expect(SwipeActionBarLook.tone(of: .boost) == .accent)
    }

    @Test("An app's own kinds are the same kind by their identifier, whatever their symbol or title")
    func customIdentity() {
        let one = SwipeActionBar.Kind.custom(id: "rewind", systemImage: "backward", title: Text(verbatim: "Rewind"))
        let same = SwipeActionBar.Kind.custom(id: "rewind", systemImage: "gobackward", title: Text(verbatim: "Back"))
        let other = SwipeActionBar.Kind.custom(id: "save", systemImage: "backward", title: Text(verbatim: "Rewind"))
        #expect(one == same)
        #expect(one.hashValue == same.hashValue)
        #expect(one != other)
        #expect(SwipeActionBar.Kind.like != .pass)
    }

    @Test("Only the buttons whose enabled state changed, and buttons added, are written")
    func enabledChanges() {
        let before = SwipeActionBarLook.enabled([.init(.pass), .init(.highlight), .init(.like)])
        let after = SwipeActionBarLook.enabled([
            .init(.pass), .init(.highlight, isEnabled: false), .init(.like), .init(.boost)
        ])
        #expect(SwipeActionBarLook.changes(from: before, to: after) == [
            SwipeActionBarLook.EnabledState(kind: .highlight, isEnabled: false),
            SwipeActionBarLook.EnabledState(kind: .boost, isEnabled: true)
        ])
        #expect(SwipeActionBarLook.changes(from: after, to: after).isEmpty)
    }

    @Test("A button with a count is one element: its name, with how many are left as its value; none without a count")
    func countIsTheValue() {
        let counted = SwipeActionBarLook.buttonAccessibility(count: 3)
        #expect(counted.element == .combined)
        #expect(counted.englishValue == "3 left")
        #expect(SwipeActionBarLook.buttonAccessibility(count: -2).englishValue == "0 left")
        let plain = SwipeActionBarLook.buttonAccessibility(count: nil)
        #expect(plain.value == nil && plain.element == .asDrawn)
    }

    @Test("A long press shows each button large, counted or not, since the bar may stop it growing with the text")
    func largeContent() {
        #expect(SwipeActionBarLook.buttonAccessibility(count: nil).showsLargeContentViewer)
        #expect(SwipeActionBarLook.buttonAccessibility(count: 3).showsLargeContentViewer)
    }

    @Test("A tap plays a selection for undo and the app's own, and an impact for what acts on the card")
    func haptics() {
        let custom = SwipeActionBar.Kind.custom(id: "rewind", systemImage: "backward", title: Text(verbatim: "Rewind"))
        #expect(SwipeActionBarLook.haptic(of: .undo) == .selection)
        #expect(SwipeActionBarLook.haptic(of: custom) == .selection)
        for kind in [SwipeActionBar.Kind.pass, .like, .highlight, .boost] {
            #expect(SwipeActionBarLook.haptic(of: kind) == .impact, "\(kind)")
        }
    }

    /// At the largest text size, four or five buttons growing as icon buttons do ran past a narrow phone's width.
    @Test(
        "Four or five buttons, one counted, stay inside a narrow phone at every text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func fitsNarrowPhone(textSize: DynamicTypeSize) throws {
        let four: [SwipeActionBar.Action] = [.init(.pass), .init(.undo), .init(.highlight, count: 3), .init(.like)]
        let five = four + [.init(.boost, count: 1)]
        for actions in [four, five] {
            try MoleculeScripts.expectInside(
                SwipeActionBar(actions: actions) { _ in },
                textSize: textSize,
                width: MoleculeScripts.narrowWidth
            )
        }
    }

    @Test("The text sizes the bar falls back to run from the largest before the accessibility sizes to the default")
    func textSizeLimits() {
        #expect(SwipeActionBarLook.largerTextSizeLimit == .xxxLarge)
        #expect(SwipeActionBarLook.smallerTextSizeLimit == .large)
        #expect(SwipeActionBarLook.smallerTextSizeLimit < SwipeActionBarLook.largerTextSizeLimit)
    }

    @Test("Each button's name is what it does, which Voice Control answers to; the app names its own")
    func names() {
        #expect(SwipeActionBarLook.title(of: .pass) == Text.kit("Pass"))
        #expect(SwipeActionBarLook.title(of: .undo) == Text.kit("Undo"))
        #expect(SwipeActionBarLook.title(of: .highlight) == Text.kit("Highlight"))
        #expect(SwipeActionBarLook.title(of: .like) == Text.kit("Like"))
        #expect(SwipeActionBarLook.title(of: .boost) == Text.kit("Boost"))
        let name = Text(verbatim: "Rewind")
        #expect(SwipeActionBarLook.title(of: .custom(id: "rewind", systemImage: "backward", title: name)) == name)
        let button = IconButton(
            title: SwipeActionBarLook.title(of: .like),
            systemImage: "heart.fill",
            style: .floating,
            role: nil
        ) {}
        #expect(button.accessibility.inputLabels.map(\.spokenEnglish) == ["Like"])
    }

    @Test("A tap writes its kind at info, an app's own kind only by its redacted identifier, then runs the action")
    func logs() {
        let log = MoleculeLog()
        var tapped: [SwipeActionBar.Kind] = []
        let events = SwipeActionBarEvents(log: log.log)
        SwipeActionBarLook.tap(.highlight, events: events) { tapped.append($0) }
        let mine = SwipeActionBar.Kind.custom(
            id: "account-42",
            systemImage: "backward",
            title: Text(verbatim: "Rewind")
        )
        SwipeActionBarLook.tap(mine, events: events) { tapped.append($0) }
        #expect(tapped == [.highlight, mine])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "actionTapped kind=highlight"),
            LogCoverageTests.Written(.info, "actionTapped kind=custom id=<redacted>")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("account-42") })
    }

    @Test(
        "How many are left reads in each language's form for one and for several",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 left", five: "5 left"),
            PluralWordsTests.Reading(language: "hi", one: "1 बाकी", five: "5 बाकी"),
            PluralWordsTests.Reading(language: "ta", one: "1 மீதம்", five: "5 மீதம்"),
            PluralWordsTests.Reading(language: "te", one: "1 మిగిలి ఉంది", five: "5 మిగిలి ఉన్నాయి")
        ]
    )
    func leftPlural(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(SwipeActionBarLook.leftWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(SwipeActionBarLook.leftWords(5), in: locale) == reading.five)
    }

    @Test(
        "The bar draws inside its frame in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let actions: [SwipeActionBar.Action] = [.init(.undo), .init(.pass), .init(.highlight, count: 3), .init(.like)]
        let bar = SwipeActionBar(actions: actions) { _ in }
        try MoleculeDirection.expectDraws(bar, width: 320, height: 96, family: family, direction: direction)
    }
}
