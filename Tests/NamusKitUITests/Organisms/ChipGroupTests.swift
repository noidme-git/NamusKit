import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ChipGroupTests {
    static func options(
        _ ids: [String],
        disabled: Set<String> = [],
        exclusive: Set<String> = []
    ) -> [FilterFacet.Option] {
        ids.map { id in
            FilterFacet.Option(
                id: id,
                title: Text(verbatim: id),
                isEnabled: !disabled.contains(id),
                isExclusive: exclusive.contains(id)
            )
        }
    }

    @Test("Of several, a tap chooses or unchooses one; past the limit it's refused at warning, and nothing changes")
    func multiple() {
        let log = ComponentLog()
        let events = ChipGroupEvents(log: log.log)
        let options = Self.options(["Hiking", "Jazz", "Travel"])
        let chosen = HeldValue<Set<String>>(["Jazz"])
        let selection = OptionSelection.multiple(chosen.binding, limit: 2)
        #expect(selection.toggleChip("Hiking", at: 0, isOn: true, options: options, events: events) == .changed)
        #expect(chosen.value == ["Hiking", "Jazz"])
        #expect(
            selection.toggleChip("Travel", at: 2, isOn: true, options: options, events: events)
                == .refused(limit: 2)
        )
        #expect(chosen.value == ["Hiking", "Jazz"])
        #expect(selection.toggleChip("Jazz", at: 1, isOn: true, options: options, events: events) == .unchanged)
        #expect(selection.toggleChip("Jazz", at: 1, isOn: false, options: options, events: events) == .changed)
        #expect(chosen.value == ["Hiking"])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chipToggled index=0 isOn=true"),
            LogCoverageTests.Written(.warning, "limitReached limit=2"),
            LogCoverageTests.Written(.info, "chipToggled index=1 isOn=false")
        ])
    }

    @Test("Of one, a tap replaces the choice; a disabled option can't be chosen; one that stands alone clears others")
    func singleAndRules() {
        let events = ChipGroupEvents(log: .disabled)
        let sizes = Self.options(["S", "M", "L"], disabled: ["L"])
        let size = HeldValue<String?>("S")
        let single = OptionSelection.single(size.binding)
        #expect(single.toggleChip("M", at: 1, isOn: true, options: sizes, events: events) == .changed)
        #expect(size.value == "M")
        #expect(single.toggleChip("L", at: 2, isOn: true, options: sizes, events: events) == .unchanged)
        #expect(size.value == "M")
        #expect(single.limit == nil)
        let any = Self.options(["Any", "Red", "Blue"], exclusive: ["Any"])
        let colours = HeldValue<Set<String>>(["Red", "Blue"])
        let multiple = OptionSelection.multiple(colours.binding, limit: nil)
        multiple.toggleChip("Any", at: 0, isOn: true, options: any, events: events)
        #expect(colours.value == ["Any"])
        multiple.toggleChip("Red", at: 1, isOn: true, options: any, events: events)
        #expect(colours.value == ["Red"])
        #expect(OptionSelection.multiple(colours.binding, limit: -3).limit == 0)
    }

    /// The chip was disabled whether or not it was chosen, so a person couldn't clear a choice that had become
    /// unavailable.
    @Test("A disabled option that's chosen still takes taps, and a tap clears it; one not chosen takes none")
    func disabledChosenClears() {
        let options = Self.options(["Hiking", "Jazz"], disabled: ["Jazz"])
        let jazz = options[1]
        #expect(ChipGroupLook.isTakingTaps(jazz, chosen: ["Jazz"]))
        #expect(!ChipGroupLook.isTakingTaps(jazz, chosen: ["Hiking"]))
        #expect(ChipGroupLook.isTakingTaps(options[0], chosen: []))
        let log = ComponentLog()
        let chosen = HeldValue<Set<String>>(["Hiking", "Jazz"])
        let selection = OptionSelection.multiple(chosen.binding, limit: nil)
        let events = ChipGroupEvents(log: log.log)
        #expect(selection.toggleChip("Jazz", at: 1, isOn: false, options: options, events: events) == .changed)
        #expect(chosen.value == ["Hiking"])
        #expect(selection.toggleChip("Jazz", at: 1, isOn: true, options: options, events: events) == .unchanged)
        #expect(chosen.value == ["Hiking"], "cleared, it can't be chosen again")
        let drawn = AppliedAccessibilityReading.values(
            in: ChipGroup(String("Interests"), options: options, selection: .constant(["Jazz"]))
        )
        #expect(drawn.contains(ChipToggle.accessibility(isOn: true)), "the chosen, disabled chip is drawn on")
    }

    @Test("VoiceOver reads the group as a container named by its title, whose chips stay toggles")
    func words() {
        let group = ChipGroupLook.accessibility(title: Text(verbatim: "Interests"))
        #expect(group.element == .container)
        #expect(AccessibilityWords(group).label == "Interests")
        let view = ChipGroup(
            String("Interests"),
            options: Self.options(["Hiking", "Jazz"]),
            selection: .constant(["Jazz"])
        )
        let applied = AppliedAccessibilityReading.values(in: view)
        #expect(applied.contains(ChipGroupLook.accessibility(title: Text(String("Interests")))))
        #expect(applied.contains(ChipToggle.accessibility(isOn: true)))
        #expect(applied.contains(ChipToggle.accessibility(isOn: false)))
        #expect(applied.contains(.hidden), "the visible title, read once, as the group's name")
    }

    /// A chip drew its option's title alone, so the counts an app gave a facet's options never showed.
    @Test("An option's count shows after its title in its chip, read with it, and Voice Control answers to the title")
    func counts() {
        let options = [
            FilterFacet.Option(id: "navy", title: Text(verbatim: "Navy"), count: 12),
            FilterFacet.Option(id: "olive", title: Text(verbatim: "Olive"))
        ]
        let view = ChipGroup(String("Colour"), options: options, selection: .constant([]))
        let applied = AppliedAccessibilityReading.values(in: view)
        let counted = ChipGroupLook.chipAccessibility(isUnavailable: false, countedTitle: Text(verbatim: "Navy"))
        #expect(applied.contains(counted), "Voice Control answers to the counted chip's title")
        #expect(AccessibilityWords(counted).inputLabels == ["Navy"])
        #expect(applied.contains(CountText.accessibility(12, noun: nil)), "the count, read in the chip's own label")
        #expect(applied.contains(ChipGroupLook.chipAccessibility(isUnavailable: false)), "a chip with no count")
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let look = ChipGroupLook.countLook(in: theme)
        #expect(look.coloring == .secondary, "quieter than the title")
        #expect(look.textStyle == ChipMetrics(theme.components.chip, in: theme).text.textStyle, "at the title's size")
    }

    /// A chip is the kit's chip toggle, which Voice Control names by its title and the keyboard's focus rings in the
    /// chip's shape (``FocusRingTests/chipRing(shape:)``); its tap area is the control minimum.
    @Test("Each chip is a control Voice Control names by its title, which takes the keyboard's focus ring")
    func voiceControl() {
        let view = ChipGroup(String("Size"), options: Self.options(["S", "M"]), selection: .constant(nil))
        let applied = AppliedAccessibilityReading.values(in: view)
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 2)
        #expect(ChipToggle.accessibility(isOn: false).label == .own, "named by the title it shows")
    }

    @Test("A refusal at the limit is announced in the kit's words, in the app's language")
    func announcement() {
        let heard = HeardAnnouncements()
        OptionSelection<String>.Outcome.refused(limit: 3).announce(
            in: Locale(identifier: "en_IN"),
            through: Announcer { heard.announce($0) }
        )
        #expect(heard.words == ["You can choose up to 3"])
    }

    @Test(
        "The limit's words, for one and for five, read in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "You can choose up to 1", five: "You can choose up to 5"),
            PluralWordsTests.Reading(language: "hi", one: "आप अधिकतम 1 चुन सकते हैं", five: "आप अधिकतम 5 चुन सकते हैं"),
            PluralWordsTests.Reading(
                language: "ta",
                one: "நீங்கள் அதிகபட்சம் 1 தேர்ந்தெடுக்கலாம்",
                five: "நீங்கள் அதிகபட்சம் 5 தேர்ந்தெடுக்கலாம்"
            ),
            PluralWordsTests.Reading(
                language: "te",
                one: "మీరు గరిష్ఠంగా 1 ఎంచుకోవచ్చు",
                five: "మీరు గరిష్ఠంగా 5 ఎంచుకోవచ్చు"
            )
        ]
    )
    func limitPlurals(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(KitWords.choiceLimit(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(KitWords.choiceLimit(5), in: locale) == reading.five)
    }

    @Test(
        "The chips run from the leading edge, the first before the second in reading order, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let options = [
            FilterFacet.Option(id: "first", title: ComponentDirection.probe(ComponentDirection.red)),
            FilterFacet.Option(id: "second", title: ComponentDirection.probe(ComponentDirection.blue))
        ]
        for layout in ChipGroup<EmptyView>.Layout.allCases {
            let group = ChipGroup(String("Colours"), options: options, selection: .constant(nil), layout: layout)
                .frame(width: 280)
            try ComponentDirection.expect(
                ComponentDirection.red,
                before: ComponentDirection.blue,
                in: group,
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "A title and a chip in each script show whole, wrapping at the largest sizes, inside the group",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let one = [FilterFacet.Option(id: "one", title: Text(verbatim: "S"))]
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ChipGroup(title, options: one, selection: .constant(nil))
        }
        let width = textSize.isAccessibilitySize ? ScriptRenderingTests.labelWidth : nil
        let chipTitle = textSize.isAccessibilitySize ? sample.title : sample.label
        try ScriptRenderingTests.checkTitle(chipTitle, textSize: textSize, width: width) { title in
            ChipGroup(
                Text(verbatim: "S"),
                options: [FilterFacet.Option(id: "one", title: title)],
                selection: .constant(nil)
            )
        }
        // With a limit, the count beside the title: side by side, or stacked under it at accessibility sizes.
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ChipGroup(title, options: one, selection: .constant(["one"]), limit: 7)
        }
        try ComponentScripts.expectNativeDigits(
            ChipGroup(String(sample.label), options: one, selection: .constant(["one"]), limit: 7),
            sample: sample,
            textSize: textSize
        )
        // An option's count, after its title in its chip.
        let counted = [FilterFacet.Option(id: "one", title: Text(verbatim: sample.label), count: 12)]
        try ComponentScripts.expectNativeDigits(
            ChipGroup(String(sample.label), options: counted, selection: .constant(nil)),
            sample: sample,
            textSize: textSize
        )
    }

    @Test("Its spacing comes from its tokens, over the theme's, and its lines' spacing follows it")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ChipGroupMetrics(ChipGroupTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.lineSpacing == standard.spacing)
        let custom = ChipGroupMetrics(ChipGroupTokens(spacing: 4, lineSpacing: 10), in: theme)
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.lineSpacing == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
