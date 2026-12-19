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

    @Test("A button with an allowance is one element: its name, with how many are left as its value; none without")
    func allowanceIsTheValue() {
        let counted = SwipeActionBarLook.buttonAccessibility(quota: .limited(remaining: 3), effectProgress: nil)
        #expect(counted.element == .combined)
        #expect(counted.englishValue == "3 left")
        let below = SwipeActionBarLook.buttonAccessibility(quota: .limited(remaining: -2), effectProgress: nil)
        #expect(below.englishValue == "0 left")
        let capped = SwipeActionBarLook.buttonAccessibility(
            quota: .limited(remaining: 9, total: 5),
            effectProgress: nil
        )
        #expect(capped.englishValue == "5 left", "never more left than the total")
        let plain = SwipeActionBarLook.buttonAccessibility(quota: nil, effectProgress: nil)
        #expect(plain.value == nil && plain.element == .asDrawn)
    }

    @Test("An unlimited allowance reads as \"Unlimited\", never as a count")
    func unlimitedReads() {
        let unlimited = SwipeActionBarLook.buttonAccessibility(quota: .unlimited, effectProgress: nil)
        #expect(unlimited.element == .combined)
        #expect(unlimited.englishValue == "Unlimited")
        // The kit's one "Unlimited", the quota meter's too, so the catalogue keeps one comment for it.
        #expect(unlimited.value == .kit(KitWords.unlimited))
        #expect(SwipeActionBarLook.unlimitedSymbol == "infinity")
    }

    @Test("A timed effect reads as how much of it is left, rounded down, after the allowance where there's one")
    func effectReads() {
        let effect = SwipeActionBarLook.buttonAccessibility(quota: nil, effectProgress: 0.409)
        #expect(effect.element == .combined)
        guard case .given(let alone)? = effect.value else {
            Issue.record("the effect reads in the kit's words round its percentage")
            return
        }
        #expect(alone.spokenWords == "40% left", "40% of what: of the effect's time")
        let both = SwipeActionBarLook.buttonAccessibility(quota: .unlimited, effectProgress: 0.4)
        guard case .given(let words)? = both.value else {
            Issue.record("the allowance and the effect read as one value")
            return
        }
        #expect(words.spokenWords.hasPrefix("Unlimited"))
        #expect(words.spokenWords.hasSuffix("40% left"))
    }

    /// The ring took its width from the ring sizes, so at the default size it floated 8 to 10 points off the button,
    /// and a button an app made wider than the ring had the ring drawn over its face.
    /// The icon buttons' widths, the theme's and wider ones an app set, each with the bar's gap, the theme's and a
    /// wider one.
    nonisolated static let ringTokens: [(buttons: IconButtonTokens, bar: SwipeActionBarTokens)] = [
        IconButtonTokens(), IconButtonTokens(diameters: [.regular: 64, .large: 80])
    ].flatMap { buttons in [SwipeActionBarTokens(), SwipeActionBarTokens(ringGap: 10)].map { (buttons, $0) } }

    /// The sizes and text scales a ring is drawn at.
    nonisolated static let ringDrawings: [(size: ControlSize, textScale: CGFloat)] = [ControlSize.regular, .large]
        .flatMap { size in [1, 1.5, 2].map { (size, CGFloat($0)) } }

    @Test(
        "A timed effect's ring clears its button by the tokens' gap, at every size, text scale and button width",
        arguments: ringTokens, ringDrawings
    )
    func ringEnclosesButton(
        tokens: (buttons: IconButtonTokens, bar: SwipeActionBarTokens),
        drawing: (size: ControlSize, textScale: CGFloat)
    ) {
        let components = Theme.Components(iconButton: tokens.buttons)
        let theme = ResolvedTheme(theme: Theme(components: components), settings: .standard)
        let gap = tokens.bar.ringGap(in: theme)
        let button = IconButtonMetrics(tokens.buttons, size: drawing.size, in: theme, textScale: drawing.textScale)
        let ring = SwipeActionBarLook.ringSide(around: button, tokens: tokens.bar, in: theme)
        let inside = ring * (1 - 2 * RingMetrics.thicknessShare)
        #expect(abs(inside - (button.diameter + 2 * gap)) < 0.001)
        let room = SwipeActionBarLook.ringRoom(ring: ring, button: button)
        #expect(abs(button.diameter + 2 * room - ring) < 0.001, "the button takes the ring's room")
    }

    @Test("The ring's gap is the theme's smallest space unless the tokens set one, and no room is kept without a ring")
    func ringDefaults() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(SwipeActionBarTokens().ringGap(in: theme) == theme.spacing.xxSmall)
        let button = IconButtonMetrics(IconButtonTokens(), size: .regular, in: theme, textScale: 1)
        #expect(SwipeActionBarLook.ringRoom(ring: nil, button: button) == 0)
    }

    @Test("A long press shows each button large, with an allowance or an effect or neither")
    func largeContent() {
        #expect(SwipeActionBarLook.buttonAccessibility(quota: nil, effectProgress: nil).showsLargeContentViewer)
        let counted = SwipeActionBarLook.buttonAccessibility(quota: .limited(remaining: 3), effectProgress: 0.2)
        #expect(counted.showsLargeContentViewer)
    }

    @Test("Only the counted buttons whose allowance moved to another band, and counted buttons added, are written")
    func quotaChanges() {
        let before = SwipeActionBarLook.quotaBands([
            .init(.pass), .init(.highlight, quota: .limited(remaining: 3)), .init(.boost, quota: .limited(remaining: 1))
        ])
        let after = SwipeActionBarLook.quotaBands([
            .init(.pass),
            .init(.highlight, quota: .limited(remaining: 2)),
            .init(.boost, quota: .limited(remaining: 0)),
            .init(.like, quota: .unlimited)
        ])
        #expect(SwipeActionBarLook.changes(from: before, to: after) == [
            SwipeActionBarLook.QuotaState(kind: .boost, band: .none),
            SwipeActionBarLook.QuotaState(kind: .like, band: .unlimited)
        ])
        #expect(SwipeActionBarLook.changes(from: after, to: after).isEmpty)
        #expect(before.map(\.kind) == [.highlight, .boost], "a button the app doesn't count has no band")
    }

    @Test("A change of allowance writes the band at debug, never the count, an app's own kind only redacted")
    func quotaLogs() {
        let log = ComponentLog()
        let events = SwipeActionBarEvents(log: log.log)
        events.quotaChanged(.highlight, band: .none)
        events.quotaChanged(.boost, band: .unlimited)
        let mine = SwipeActionBar.Kind.custom(id: "account-42", systemImage: "star", title: Text(verbatim: "Star"))
        events.quotaChanged(mine, band: .some)
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "quota kind=highlight band=none"),
            LogCoverageTests.Written(.debug, "quota kind=boost band=unlimited"),
            LogCoverageTests.Written(.debug, "quota kind=custom id=<redacted> band=some")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("account-42") })
    }

    @Test("A tap plays a selection for undo and the app's own, and an impact for what acts on the card", arguments: [
        (SwipeActionBar.Kind.undo, Theme.HapticEvent.selection),
        (.custom(id: "rewind", systemImage: "backward", title: Text(verbatim: "Rewind")), .selection),
        (.pass, .impact),
        (.like, .impact),
        (.highlight, .impact),
        (.boost, .impact)
    ])
    func haptics(kind: SwipeActionBar.Kind, haptic: Theme.HapticEvent) {
        #expect(SwipeActionBarLook.haptic(of: kind) == haptic)
    }

    /// At the largest text size, four or five buttons growing as icon buttons do ran past a narrow phone's width.
    @Test(
        "Four or five buttons, counted, unlimited or boosted, stay inside a narrow phone at every text size",
        arguments: ScriptRenderingTests.textSizes, [4, 5]
    )
    func fitsNarrowPhone(textSize: DynamicTypeSize, count: Int) throws {
        let actions: [SwipeActionBar.Action] = [
            .init(.pass), .init(.undo), .init(.highlight, quota: .limited(remaining: 3)), .init(.like),
            .init(.boost, quota: .unlimited, effectProgress: 0.4)
        ]
        try ComponentScripts.expectInside(
            SwipeActionBar(actions: Array(actions.prefix(count))) { _ in },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("The text sizes the bar falls back to run from the largest before the accessibility sizes to the default")
    func textSizeLimits() {
        #expect(SwipeActionBarLook.largerTextSizeLimit == .xxxLarge)
        #expect(SwipeActionBarLook.smallerTextSizeLimit == .large)
        #expect(SwipeActionBarLook.smallerTextSizeLimit < SwipeActionBarLook.largerTextSizeLimit)
    }

    @Test("Each button's name is what it does, which Voice Control answers to; the app names its own")
    func names() throws {
        #expect(SwipeActionBarLook.title(of: .pass).spokenWords == "Pass")
        #expect(SwipeActionBarLook.title(of: .undo).spokenWords == "Undo")
        #expect(SwipeActionBarLook.title(of: .highlight).spokenWords == "Highlight")
        #expect(SwipeActionBarLook.title(of: .like) == Text(KitWords.like))
        #expect(SwipeActionBarLook.title(of: .boost).spokenWords == "Boost")
        let name = Text(verbatim: "Rewind")
        let custom = SwipeActionBar.Kind.custom(id: "rewind", systemImage: "backward", title: name)
        #expect(SwipeActionBarLook.title(of: custom) == name)
        // The words a deck announces are the button's, and the app's own kind has none of the kit's.
        for kind in [SwipeActionBar.Kind.pass, .undo, .highlight, .like, .boost] {
            let words = try #require(SwipeActionBarLook.words(of: kind))
            #expect(String(localized: words) == SwipeActionBarLook.title(of: kind).spokenWords)
        }
        #expect(SwipeActionBarLook.words(of: custom) == nil)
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
        let log = ComponentLog()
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
        #expect(BuiltStrings.string(KitWords.left(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(KitWords.left(5), in: locale) == reading.five)
    }

    @Test(
        "The bar draws inside its frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let actions: [SwipeActionBar.Action] = [
            .init(.undo), .init(.pass), .init(.highlight, quota: .limited(remaining: 3)), .init(.like),
            .init(.boost, quota: .unlimited, effectProgress: 0.4)
        ]
        let bar = SwipeActionBar(actions: actions) { _ in }
        try ComponentDirection.expectDraws(bar, width: 320, height: 96, family: family, direction: direction)
    }
}
