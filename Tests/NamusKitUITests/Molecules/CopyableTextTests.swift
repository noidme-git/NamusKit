import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CopyableTextTests {
    @Test("The button copies, then shows a checkmark in the success tone until it settles, unless the tokens say")
    func copiedLook() {
        let standard = CopyableTextTokens()
        #expect(CopyableTextLook.symbol(isShowingCopied: false, tokens: standard) == "doc.on.doc")
        #expect(CopyableTextLook.symbol(isShowingCopied: true, tokens: standard) == "checkmark")
        #expect(CopyableTextLook.tone(isShowingCopied: false, tokens: standard) == .accent)
        #expect(CopyableTextLook.tone(isShowingCopied: true, tokens: standard) == .success)
        let tokens = CopyableTextTokens(copySymbol: "square.on.square", copiedTone: .accent)
        #expect(CopyableTextLook.symbol(isShowingCopied: false, tokens: tokens) == "square.on.square")
        #expect(CopyableTextLook.tone(isShowingCopied: true, tokens: tokens) == .accent)
    }

    @Test("Copying puts the string on the pasteboard, writes that it did, never the string, and announces \"Copied\"")
    func copies() {
        let log = ComponentLog()
        let copied = HeardAnnouncements()
        let heard = HeardAnnouncements()
        CopyableTextLook.copy(
            "SAVE10",
            to: Pasteboard { copied.announce($0) },
            events: CopyableTextEvents(log: log.log),
            announcer: Announcer { heard.announce($0) },
            locale: Locale(identifier: "en")
        )
        #expect(copied.words == ["SAVE10"])
        #expect(heard.words == ["Copied"])
        #expect(log.written == [LogCoverageTests.Written(.info, "copied")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("SAVE10") })
    }

    @Test("The checkmark settles after its time on the clock it's given; a copy again first starts it over")
    func settles() async {
        let clock = ImmediateClock()
        #expect(await CopyableTextLook.settles(stopwatch: Stopwatch(clock)))
        #expect(clock.sleeps == [CopyableTextLook.copiedFor])
        let wait = Task { await CopyableTextLook.settles(stopwatch: Stopwatch(ManualClock())) }
        wait.cancel()
        #expect(await wait.value == false)
    }

    @Test("VoiceOver reads one button: the label with the string as its value, or the string; Voice Control: \"Copy\"")
    func spokenWords() {
        let labelled = CopyableTextLook.accessibility(text: "ORD-1", label: Text(verbatim: "Order ID"))
        #expect(labelled.spokenGivenLabel == "Order ID")
        #expect(labelled.value?.spokenEnglish == "ORD-1")
        #expect(labelled.traits.contains(.isButton))
        #expect(labelled.activation == ViewAccessibility.ActionValue(CopyableTextLook.Copy.copy))
        #expect(labelled.inputLabels.map(\.spokenEnglish) == ["Copy", "Order ID"])
        let bare = CopyableTextLook.accessibility(text: "SAVE10", label: nil)
        #expect(bare.spokenGivenLabel == "SAVE10")
        #expect(bare.value == nil)
        #expect(bare.element == .ignoringParts)
    }

    @Test("As drawn, activating the element copies, as VoiceOver's double tap does")
    func activationCopies() throws {
        let view = CopyableText("SAVE10").environment(\.locale, Locale(identifier: "en"))
        let applied = AppliedAccessibilityReading.values(in: view)
        #expect(applied.contains { $0.activation == ViewAccessibility.ActionValue(CopyableTextLook.Copy.copy) })
    }

    /// The button's checkmark came in with the system's replace effect even under Reduce Motion. The Mac draws no
    /// animation off screen, so the transition is read where the code sets it, as ``ContentTransitionTests`` reads the
    /// kit's.
    @Test("Its checkmark comes in as the theme swaps symbols, so it fades under Reduce Motion rather than moving")
    func swapsAsTheThemeMoves() throws {
        #expect(try ContentTransitionTests.swapsThroughTheOwner("Molecules/CopyableText.swift"))
    }

    @Test(
        "The string and its button draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            CopyableText("SAVE10", label: Text(verbatim: "Coupon")),
            width: 200,
            height: 56,
            family: family,
            direction: direction
        )
    }

    @Test("A long string wraps inside a narrow phone at the largest text size", arguments: ScriptSample.all)
    func wraps(sample: ScriptSample) throws {
        try ComponentScripts.expectInside(
            CopyableText("https://example.com/invite/\(sample.language)/ABCDEFGHIJKLMNOP"),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
