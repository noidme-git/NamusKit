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

    /// What the button writes for a hold of two seconds that goes through `events`, as the hold's phases report them.
    static func written(_ events: [HoldPhase.Event]) -> [LogCoverageTests.Written] {
        let log = MoleculeLog()
        let buttonEvents = HoldToConfirmButtonEvents(log: log.log)
        var phase = HoldPhase.idle
        for event in events {
            let step = phase.next(event, duration: 2)
            phase = step.phase
            if let report = step.report {
                HoldToConfirmLook.report(report, events: buttonEvents)
            }
            if step.acts {
                HoldToConfirmLook.confirm(source: .hold, events: buttonEvents) {}
            }
        }
        return log.written
    }

    @Test("A hold let go early is written as begun and cancelled, with how far it got")
    func letGo() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        #expect(Self.written([.pressed(start), .released(start.addingTimeInterval(0.6))]) == [
            LogCoverageTests.Written(.debug, "holdBegan"),
            LogCoverageTests.Written(.debug, "holdCancelled band=1")
        ])
    }

    @Test("A hold that runs its time is confirmed, never cancelled, whether SwiftUI tells of the release first or last")
    func completedHold() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        let end = start.addingTimeInterval(2)
        let confirmed = [
            LogCoverageTests.Written(.debug, "holdBegan"),
            LogCoverageTests.Written(.info, "confirmed source=hold")
        ]
        #expect(Self.written([.pressed(start), .completed, .released(end)]) == confirmed)
        #expect(Self.written([.pressed(start), .released(end), .completed]) == confirmed)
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
        #expect(BuiltStrings.string(KitWords.cancel, in: Locale(identifier: "en")) == "Cancel")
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

    /// The button, titled "Send SOS", in danger.
    static var sendSOS: HoldToConfirmButton {
        HoldToConfirmButton(String("Send SOS"), tone: .danger, confirmationTitle: Text(verbatim: "Send?")) {}
    }

    /// How tall the kit's other buttons of the hold-to-confirm button's size are in `family`, with the same title: its
    /// line and the theme's padding for the size, as ``ButtonMetrics`` gives it.
    static func kitButtonHeight(in family: Theme.Family) throws -> CGFloat {
        let button = Button(String("Send SOS")) {}
            .buttonStyle(.secondary)
            .controlSize(family.theme.components.holdToConfirmButton.controlSize ?? .large)
        let image = try #require(OffscreenDrawing.image(of: button.theme(family.theme), scale: 1))
        return CGFloat(image.height)
    }

    @Test("The ring sits on the title's line, so the button is as tall as the kit's other buttons of its size",
          arguments: Theme.Family.allCases)
    func height(family: Theme.Family) throws {
        let image = try #require(OffscreenDrawing.image(of: Self.sendSOS.theme(family.theme), scale: 1))
        #expect(CGFloat(image.height) == (try Self.kitButtonHeight(in: family)), "\(family)")
    }

    @Test(
        "The ring and title draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try MoleculeDirection.expectDraws(
            Self.sendSOS,
            width: 220,
            height: try Self.kitButtonHeight(in: family),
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
