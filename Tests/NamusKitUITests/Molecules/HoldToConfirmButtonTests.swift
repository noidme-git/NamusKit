import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct HoldToConfirmButtonTests {
    @Test("A hold that's let go early is written with how far it got, in quarters", arguments: [
        (0.1, 0), (0.25, 1), (0.6, 2), (0.99, 3), (1.5, 3), (-1, 0), (Double.nan, 0)
    ])
    func band(progress: Double, quarters: Int) {
        #expect(HoldToConfirmLook.band(of: progress) == quarters)
    }

    @Test("A hold begins as the ring leaves empty, and is cancelled as it empties, unless the hold acted")
    func progress() {
        let log = MoleculeLog()
        let events = HoldToConfirmButtonEvents(log: log.log)
        #expect(!HoldToConfirmLook.progressChanged(from: 0, to: 0.05, holdCompleted: false, events: events))
        #expect(!HoldToConfirmLook.progressChanged(from: 0.05, to: 0.3, holdCompleted: false, events: events))
        #expect(!HoldToConfirmLook.progressChanged(from: 0.3, to: 0, holdCompleted: false, events: events))
        // A completed hold keeps its mark while the ring is full, and empties without a cancel.
        #expect(HoldToConfirmLook.progressChanged(from: 1, to: 0.5, holdCompleted: true, events: events))
        #expect(!HoldToConfirmLook.progressChanged(from: 0.5, to: 0, holdCompleted: true, events: events))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "holdBegan"),
            LogCoverageTests.Written(.debug, "holdCancelled band=1")
        ])
    }

    @Test("Confirming writes where from, never the title, and runs the action once")
    func confirm() {
        let log = MoleculeLog()
        var ran = 0
        HoldToConfirmLook.confirm(source: .hold, events: HoldToConfirmButtonEvents(log: log.log)) { ran += 1 }
        HoldToConfirmLook.confirm(source: .accessibility, events: HoldToConfirmButtonEvents(log: log.log)) { ran += 1 }
        #expect(ran == 2)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "confirmed source=hold"),
            LogCoverageTests.Written(.info, "confirmed source=accessibility")
        ])
    }

    @Test("VoiceOver reads a button by its title that asks before acting; Voice Control answers to the title")
    func spokenWords() {
        let button = HoldToConfirmLook.accessibility(title: Text(verbatim: "Send SOS"), isEnabled: true)
        #expect(button.element == .ignoringParts)
        #expect(button.spokenGivenLabel == "Send SOS")
        #expect(button.englishHint == "Asks you to confirm")
        #expect(button.traits.contains(.isButton))
        #expect(button.activation == ViewAccessibility.ActionValue(HoldToConfirmLook.Ask.ask))
        #expect(button.inputLabels.map(\.spokenEnglish) == ["Send SOS"])
        #expect((button.minimumHitSide ?? 0) >= HitArea.minimumSize)
        let disabled = HoldToConfirmLook.accessibility(title: Text(verbatim: "Send SOS"), isEnabled: false)
        #expect(disabled.hint == nil)
        #expect(disabled.activation == nil)
        #expect(BuiltStrings.string(HoldToConfirmLook.cancelWords, in: Locale(identifier: "en")) == "Cancel")
    }

    @Test("As drawn, activating the button asks first: the action doesn't run, and the hold offers no action")
    func activationAsks() throws {
        var ran = 0
        let button = HoldToConfirmButton(String("Send SOS"), confirmationTitle: Text(verbatim: "Send?")) { ran += 1 }
        let drawn = DrawnAccessibility(button)
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(HoldToConfirmLook.Ask.ask) }
        #expect(ran == 0)
        // The button owns what VoiceOver offers: the hold underneath names no action and adds no hint.
        #expect(drawn.applied.allSatisfy { $0.actions.isEmpty })
        #expect(HoldLook.accessibility(label: Text(verbatim: "Send SOS"), isEnabled: true, offering: .ownedByControl)
            == ViewAccessibility(minimumHitSide: HitArea.minimumSize))
    }

    @Test("The tokens an app sets for a part of it override the theme's, value by value")
    func tokens() {
        let theme = HoldToConfirmButtonTokens(controlSize: .large, symbol: "hand.tap")
        let merged = theme.overridden(by: HoldToConfirmButtonTokens(symbol: "sos", spacing: 4))
        #expect(merged.controlSize == .large)
        #expect(merged.symbol == "sos")
        #expect(merged.spacing == 4)
        #expect(HoldToConfirmButtonTokens().symbol == nil)
    }

    @Test(
        "The ring and title draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try MoleculeDirection.expectDraws(
            HoldToConfirmButton(String("Send SOS"), tone: .danger, confirmationTitle: Text(verbatim: "Send?")) {},
            width: 220,
            height: 56,
            family: family,
            direction: direction
        )
    }

    @Test("A title in each script shows whole on a narrow phone at the largest text size", arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try MoleculeScripts.checkNarrowTitle(sample.title, textSize: .accessibility5) { title in
            HoldToConfirmButton(title, confirmationTitle: Text(verbatim: "?")) {}
        }
    }
}
