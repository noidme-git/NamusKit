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
        let log = ComponentLog()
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
        // The release told a few milliseconds short of the time, as SwiftUI's report of the press can come late.
        #expect(Self.written([.pressed(start), .released(end.addingTimeInterval(-0.004)), .completed]) == confirmed)
    }

    @Test("Return and Space ask, as they activate any button; disabled, or for another key, nothing asks or is handled")
    func keys() {
        var asked = 0
        for key in [KeyEquivalent.return, .space] {
            let result = HoldToConfirmLook.keyPress(key, isEnabled: true) { asked += 1 }
            #expect(result == .handled, "\(key)")
        }
        #expect(asked == 2)
        for key in [KeyEquivalent.return, .space] {
            let result = HoldToConfirmLook.keyPress(key, isEnabled: false) { asked += 1 }
            #expect(result == .ignored, "\(key)")
        }
        let other = HoldToConfirmLook.keyPress("a", isEnabled: true) { asked += 1 }
        #expect(other == .ignored)
        #expect(asked == 2)
        #expect(HoldToConfirmLook.askingKeys == [.return, .space])
    }

    @Test(
        "With the keyboard's focus the button draws the theme's ring; without it, none",
        arguments: Theme.Family.allCases
    )
    func focusRing(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let ring = FocusRingLook.color(in: palette, borders: family.theme.borders)
        func pixels(isFocused: Bool) throws -> Pixels {
            let face = HoldToConfirmButtonFace(
                title: Text(verbatim: "Send SOS"),
                tone: .danger,
                held: 0,
                isFocused: isFocused
            )
            return try ComponentDirection.draw(face, in: family, direction: .leftToRight)
        }
        let focused = try pixels(isFocused: true)
        let unfocused = try pixels(isFocused: false)
        let ringed = focused.count(of: ring, inColumns: 0..<focused.width)
        #expect(ringed > unfocused.count(of: ring, inColumns: 0..<unfocused.width), "\(family)")
    }

    @Test("Confirming writes where from, never the title, and runs the action once")
    func confirm() {
        let log = ComponentLog()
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
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Self.sendSOS,
            width: 220,
            height: try Self.kitButtonHeight(in: family),
            family: family,
            direction: direction
        )
    }

    @Test(
        "The ring leads and the title follows, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let button = HoldToConfirmButton(
            ComponentDirection.probe(ComponentDirection.red),
            confirmationTitle: Text(verbatim: "Send?")
        ) {}
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: false,
            in: button,
            family: family,
            direction: direction
        )
    }

    @Test("A title in each script shows whole on a narrow phone at the largest text size", arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: .accessibility5) { title in
            HoldToConfirmButton(title, confirmationTitle: Text(verbatim: "?")) {}
        }
    }
}
