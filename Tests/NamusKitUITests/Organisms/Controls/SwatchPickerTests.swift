import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SwatchPickerTests {
    static let red = Color(red: 1, green: 0, blue: 0)
    static let blue = Color(red: 0, green: 0, blue: 1)

    static func options(_ count: Int, unavailable: Set<Int> = []) -> [SwatchPicker.Option] {
        (0..<count).map { index in
            SwatchPicker.Option(
                id: "colour\(index)",
                name: Text(verbatim: "Colour \(index)"),
                fill: .color(index.isMultiple(of: 2) ? red : blue),
                isAvailable: !unavailable.contains(index)
            )
        }
    }

    @Test("A tap chooses its swatch, written at info by its position; a tap on the chosen one changes nothing")
    func choose() {
        let log = ComponentLog()
        let events = SwatchPickerEvents(log: log.log)
        let chosen = HeldValue<String?>("colour0")
        let options = Self.options(3, unavailable: [2])
        #expect(SwatchPickerLook.choose(options[1], at: 1, selection: chosen.binding, events: events))
        #expect(chosen.value == "colour1")
        #expect(!SwatchPickerLook.choose(options[1], at: 1, selection: chosen.binding, events: events))
        #expect(SwatchPickerLook.choose(options[2], at: 2, selection: chosen.binding, events: events))
        #expect(chosen.value == "colour2", "one that's unavailable can be chosen, to show it's out of stock")
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chosen index=1"),
            LogCoverageTests.Written(.info, "chosen index=2")
        ])
    }

    /// The haptic played on every change of the selection, so a colour the app chose as the product loaded, or once it
    /// came back in stock, buzzed with no touch.
    @Test("A person's choice plays the haptic; the one already chosen, or a change the app makes, plays none")
    func hapticFollowsThePerson() async throws {
        let options = Self.options(3)
        func picker(_ chosen: String?) -> some View {
            SwatchPicker(String("Colour"), options: options, selection: .constant(chosen))
        }
        let drawn = DrawnAccessibility(picker(nil))
        #expect(drawn.appliedHaptics == [.selection])
        drawn.show(picker("colour0"))
        drawn.show(picker("colour2"))
        #expect(drawn.playedHaptics.isEmpty, "the app chose, then chose again: nothing a person did")
        try drawn.activate(named: "Colour 2")
        await settle()
        drawn.draw()
        #expect(drawn.playedHaptics.isEmpty, "the chosen one again changes nothing")
        try drawn.activate(named: "Colour 1")
        await settle()
        drawn.draw()
        #expect(drawn.playedHaptics == [.selection], "the person's own choice, whatever the app makes of it")
    }

    @Test("A change of the choice is written at debug by position, and a choice that's unavailable as such")
    func selectionWritten() {
        let log = ComponentLog()
        let options = Self.options(3, unavailable: [2])
        func picker(_ chosen: String?) -> some View {
            SwatchPicker(String("Colour"), options: options, selection: .constant(chosen)).log(log.log)
        }
        let stage = Stage(picker("colour0"))
        stage.show(picker("colour2"))
        stage.show(picker(nil))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "selection index=2"),
            LogCoverageTests.Written(.debug, "unavailableChosen index=2"),
            LogCoverageTests.Written(.debug, "selection index=none")
        ])
    }

    @Test("Past the most shown, the rest wait behind +3; the chosen one always shows; showing all is written")
    func overflow() {
        let options = Self.options(6)
        #expect(SwatchPickerLook.shown(options, maximumShown: 3, chosen: nil, isShowingAll: false).map(\.element.id)
            == ["colour0", "colour1", "colour2"])
        let withChosen = SwatchPickerLook.shown(options, maximumShown: 3, chosen: "colour5", isShowingAll: false)
        #expect(withChosen.map(\.element.id) == ["colour0", "colour1", "colour2", "colour5"])
        #expect(withChosen.map(\.offset) == [0, 1, 2, 5], "the chosen one past the most shown keeps its position")
        #expect(SwatchPickerLook.shown(options, maximumShown: 3, chosen: nil, isShowingAll: true).count == 6)
        #expect(SwatchPickerLook.shown(options, maximumShown: nil, chosen: nil, isShowingAll: false).count == 6)
        let log = ComponentLog()
        let isShowingAll = HeldValue(false)
        SwatchPickerLook.showAll(
            isShowingAll.binding,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: SwatchPickerEvents(log: log.log)
        )
        #expect(isShowingAll.value)
        #expect(log.written == [LogCoverageTests.Written(.info, "showAll")])
        #expect(AccessibilityWords(SwatchPickerLook.overflowAccessibility(3)).label == "Show 3 more")
    }

    @Test("Once +3 shows them all, VoiceOver moves to the first swatch it showed, as the chip goes")
    func focusAfterShowingAll() {
        let options = Self.options(6)
        #expect(SwatchPickerLook.firstRevealed(options, maximumShown: 3, chosen: nil) == "colour3")
        #expect(SwatchPickerLook.firstRevealed(options, maximumShown: 3, chosen: "colour3") == "colour4",
                "the chosen one past the most shown showed already")
        #expect(SwatchPickerLook.firstRevealed(options, maximumShown: 6, chosen: nil) == nil, "none was waiting")
        #expect(SwatchPickerLook.firstRevealed(options, maximumShown: nil, chosen: nil) == nil)
        #expect(SwatchPickerLook.firstRevealed(options, maximumShown: 0, chosen: nil) == "colour0")
    }

    @Test("VoiceOver reads each swatch by its name, selected or unavailable, in a container named by the title")
    func words() throws {
        let options = Self.options(3, unavailable: [2])
        let chosen = SwatchPickerLook.accessibility(options[0], isSelected: true, index: 0)
        #expect(AccessibilityWords(chosen).label == "Colour 0")
        #expect(chosen.traits == .isSelected)
        #expect(AccessibilityWords(chosen).inputLabels == ["Colour 0"])
        let unavailable = SwatchPickerLook.accessibility(options[2], isSelected: false, index: 2)
        #expect(AccessibilityWords(unavailable).value == "Unavailable")
        let applied = AppliedAccessibilityReading.values(
            in: SwatchPicker(String("Colour"), options: options, selection: .constant("colour0"))
        )
        #expect(applied.contains(SwatchPickerLook.containerAccessibility(title: Text(String("Colour")))))
        #expect(applied.contains(chosen))
        #expect(applied.contains(unavailable))
        let drawn = DrawnAccessibility(SwatchPicker(String("Colour"), options: options, selection: .constant(nil)))
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(1) }
    }

    @Test("A pattern that fails to load shows the failed placeholder, with no retry of its own; a tap still chooses it")
    func failedPattern() async throws {
        let log = ComponentLog()
        let chosen = HeldValue<String?>(nil)
        let name = Text(verbatim: "Navy check")
        let pattern = SwatchPicker.Option(
            id: "check",
            name: name,
            fill: .image(ImageReference(id: "check-pattern", accessibilityLabel: name))
        )
        let drawn = DrawnAccessibility(
            SwatchPicker(String("Pattern"), options: [pattern], selection: chosen.binding)
                .imageLoader(FakeImageLoader(.failure))
                .log(log.log)
        )
        let failed = ImagePlaceholder.Reason.failed.accessibility(label: name)
        // The load runs in the image's task, which a yield lets finish; the next drawing shows how it ended.
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the pattern's load failed, and the swatch shows so")
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "no button of its own to try again")
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(0) }
        #expect(chosen.value == "check", "a tap on the swatch is the picker's, and chooses it")
        #expect(log.written.contains(LogCoverageTests.Written(.info, "chosen index=0")))
    }

    @Test(
        "The swatches run from the leading edge, the first before the second, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let picker = SwatchPicker(String("Colour"), options: Self.options(2), selection: .constant(nil))
            .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: picker,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A title and a chosen name in each script show whole, and the overflow in the script's digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            SwatchPicker(title, options: Self.options(2), selection: .constant(nil))
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { name in
            SwatchPicker(
                Text(verbatim: "Colour"),
                options: [SwatchPicker.Option(id: "one", name: name, fill: .color(Self.red))],
                selection: .constant("one")
            )
        }
        try ComponentScripts.expectNativeDigits(
            SwatchPicker(String(sample.label), options: Self.options(12), selection: .constant(nil), maximumShown: 2),
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its spacing comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(SwatchPickerTokens().spacing(in: theme) == theme.spacing.small)
        #expect(SwatchPickerTokens(spacing: 5).spacing(in: theme)
            == TokenSafety.length((5 * theme.density.scale).rounded()))
    }
}
