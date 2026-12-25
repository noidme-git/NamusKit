import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct RecordingBarTests {
    /// A fixed moment the tests measure recordings to.
    nonisolated static let now = Date(timeIntervalSince1970: 1_796_000_000)
    /// Levels of a short recording, loud in the middle.
    static let levels: [Double] = [0.1, 0.4, 0.8, 0.6, 0.2, 0.05]

    /// The three phases a recording goes through, 12 seconds in: also the arguments of the tests run in each.
    nonisolated static let allPhases: [RecordingPhase] = [
        .held(since: now.addingTimeInterval(-12)),
        .locked(since: now.addingTimeInterval(-12)),
        .paused(length: .seconds(12))
    ]

    @Test("While it records the bar says Recording, and on hold Recording paused")
    func statusWords() {
        #expect(String(localized: RecordingBarLook.statusWords(.held(since: Self.now))) == "Recording")
        #expect(String(localized: RecordingBarLook.statusWords(.locked(since: Self.now))) == "Recording")
        #expect(String(localized: RecordingBarLook.statusWords(.paused(length: .seconds(3)))) == "Recording paused")
    }

    @Test("A held recording offers no buttons: the finger on the send button cancels or locks it")
    func heldButtons() {
        let buttons = RecordingBarLook.buttons(
            for: .held(since: Self.now),
            canPause: true,
            canResume: true,
            canSend: true
        )
        #expect(buttons.isEmpty)
    }

    @Test("Locked, it offers Delete, then Pause and Send where the app gives them")
    func lockedButtons() {
        let phase = RecordingPhase.locked(since: Self.now)
        #expect(RecordingBarLook.buttons(for: phase, canPause: true, canResume: true, canSend: true) == [
            .delete, .pause, .send
        ])
        #expect(RecordingBarLook.buttons(for: phase, canPause: false, canResume: false, canSend: false) == [.delete])
    }

    @Test("On hold, it offers Delete, then Resume and Send where the app gives them")
    func pausedButtons() {
        let phase = RecordingPhase.paused(length: .seconds(4))
        #expect(RecordingBarLook.buttons(for: phase, canPause: true, canResume: true, canSend: true) == [
            .delete, .resume, .send
        ])
        #expect(RecordingBarLook.buttons(for: phase, canPause: true, canResume: false, canSend: true) == [
            .delete, .send
        ])
    }

    @Test("Each button names what it does to the recording, never a gesture")
    func buttonNames() {
        #expect(String(localized: RecordingBarButton.delete.title) == "Delete Recording")
        #expect(String(localized: RecordingBarButton.pause.title) == "Pause Recording")
        #expect(String(localized: RecordingBarButton.resume.title) == "Resume Recording")
        #expect(String(localized: RecordingBarButton.send.title) == "Send")
    }

    @Test("The length it writes is a band: the time since it began while it runs, its length on hold")
    func lengthBand() {
        func band(_ phase: RecordingPhase) -> DurationBand {
            RecordingBarLook.lengthBand(phase, now: Self.now)
        }
        #expect(band(.held(since: Self.now.addingTimeInterval(-5))) == .underTenSeconds)
        #expect(band(.locked(since: Self.now.addingTimeInterval(-75))) == .underFiveMinutes)
        #expect(band(.paused(length: .seconds(42))) == .underOneMinute)
        #expect(band(.paused(length: .seconds(600))) == .longer)
        // A start ahead of the device's clock counts as none, never a negative length.
        #expect(band(.locked(since: Self.now.addingTimeInterval(30))) == .underTenSeconds)
    }

    @Test("Its buttons run the app's actions and write them at info, Send with the length's band, never the length")
    func actions() {
        let log = ComponentLog()
        var ran: [String] = []
        let actions = RecordingBarActions(
            onDelete: { ran.append("delete") },
            onPause: { ran.append("pause") },
            onResume: { ran.append("resume") },
            onSend: { ran.append("send") }
        )
        let events = RecordingBarEvents(log: log.log)
        let locked = RecordingPhase.locked(since: Self.now.addingTimeInterval(-42))
        for button in [RecordingBarButton.pause, .delete, .send] {
            RecordingBarLook.tap(button, phase: locked, now: Self.now, events: events, actions: actions)
        }
        let paused = RecordingPhase.paused(length: .seconds(3))
        RecordingBarLook.tap(.resume, phase: paused, now: Self.now, events: events, actions: actions)
        #expect(ran == ["pause", "delete", "send", "resume"])
        #expect(log.written == [
            Written(.info, "pauseTapped"),
            Written(.info, "deleteTapped"),
            Written(.info, "sendTapped length=underOneMinute"),
            Written(.info, "resumeTapped")
        ])
    }

    @Test("It writes its phase at debug as it shows, as the phase changes, and as it goes; a new start isn't a change")
    func phases() {
        let log = ComponentLog()
        func bar(_ phase: RecordingPhase, isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                RecordingBar(phase: phase, levels: Self.levels, onDelete: {}, onPause: {}, onResume: {}, onSend: {})
            }
            .log(log.log)
        }
        let stage = Stage(bar(.held(since: Self.now), isShown: true))
        stage.show(bar(.locked(since: Self.now), isShown: true))
        stage.show(bar(.paused(length: .seconds(9)), isShown: true))
        stage.show(bar(.locked(since: Self.now.addingTimeInterval(9)), isShown: true))
        stage.show(bar(.locked(since: Self.now.addingTimeInterval(20)), isShown: true))
        stage.show(bar(.locked(since: Self.now), isShown: false))
        #expect(log.written == [
            Written(.debug, "appeared phase=held"),
            Written(.debug, "changed phase=locked"),
            Written(.debug, "changed phase=paused"),
            Written(.debug, "changed phase=locked"),
            Written(.debug, "disappeared")
        ])
    }

    @Test("VoiceOver reads the status as one element, Recording or Recording paused, with the time as its value")
    func accessibility() {
        let nine = RecordingPhase.paused(length: .seconds(9))
        let paused = AccessibilityWords(RecordingBarLook.statusAccessibility(nine, now: Self.now))
        #expect(paused.label == "Recording paused")
        #expect(paused.value == "9 seconds")
        let twelve = RecordingPhase.locked(since: Self.now.addingTimeInterval(-12))
        let locked = RecordingBarLook.statusAccessibility(twelve, now: Self.now)
        #expect(AccessibilityWords(locked).label == "Recording")
        #expect(AccessibilityWords(locked).value == "12 seconds")
        #expect(locked.traits.contains(.updatesFrequently), "a running time is read on focus, never each second")
        #expect(RecordingBarLook.hintAccessibility.isHidden, "the hint names a gesture; the send button's actions act")
    }

    @Test("The drawn bar applies its status, hides its hint while held, and names its buttons")
    func applied() {
        let recordingWords = ViewAccessibility.Label.words(.kit(RecordingBarLook.statusWords(.held(since: Self.now))))
        let held = AppliedAccessibilityReading.values(in: RecordingBar(phase: .held(since: Self.now), onDelete: {}))
        #expect(held.contains { $0.label == recordingWords && $0.traits.contains(.updatesFrequently) })
        #expect(held.contains(RecordingBarLook.hintAccessibility))
        let paused = AppliedAccessibilityReading.values(
            in: RecordingBar(phase: .paused(length: .seconds(9)), onDelete: {}, onSend: {})
        )
        #expect(paused.contains(RecordingBarLook.statusAccessibility(.paused(length: .seconds(9)), now: Self.now)))
        // Delete and Send each take taps over the minimum area.
        let controls = paused.map(AccessibilityStructure.init)
            .filter { $0 == AccessibilityStructure(ButtonChromeLook.labelAccessibility) }
        #expect(controls.count >= 2)
    }

    /// On hold with the app's player, the bar dropped its ring and "Recording paused": only the player showed.
    @Test("Given the app's player, the bar on hold shows it after the ring, read as Recording paused, with no time")
    func preview() {
        let marker = ViewAccessibility.reading(.given(Text(verbatim: "The app's player")))
        let pausedStatus = RecordingBarLook.statusAccessibility(.paused(length: .seconds(9)), now: Self.now)
        let withPlayer = AppliedAccessibilityReading.values(
            in: RecordingBar(phase: .paused(length: .seconds(9)), onDelete: {}, preview: {
                Color.clear.frame(width: 40, height: 20).viewAccessibility(marker)
            })
        )
        #expect(withPlayer.contains(marker))
        #expect(withPlayer.contains(RecordingBarLook.pausedAccessibility), "the ring marks the hold")
        #expect(AccessibilityWords(RecordingBarLook.pausedAccessibility).label == "Recording paused")
        #expect(RecordingBarLook.pausedAccessibility.value == nil, "the player reads the length")
        #expect(!withPlayer.contains(pausedStatus))
        // While it records, the player waits for the hold: the status shows.
        let recording = AppliedAccessibilityReading.values(
            in: RecordingBar(phase: .locked(since: Self.now), onDelete: {}, preview: {
                Color.clear.frame(width: 40, height: 20).viewAccessibility(marker)
            })
        )
        #expect(!recording.contains(marker))
    }

    @Test(
        "It draws inside its frame in every theme and direction, in every phase",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        for phase in Self.allPhases {
            // Room round the bar for the shadow the elevated family gives its surface.
            try ComponentDirection.expectDraws(
                RecordingBar(phase: phase, levels: Self.levels, onDelete: {}, onPause: {}, onResume: {}, onSend: {})
                    .padding(20),
                width: 380,
                height: 160,
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "On hold, its length shows in each script's digits, inside a narrow phone's width at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectNativeDigits(
            RecordingBar(phase: .paused(length: .seconds(47)), levels: Self.levels, onDelete: {}, onSend: {}),
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "In every phase, with every button, it stays inside a narrow phone's width at the largest text size",
        arguments: RecordingBarTests.allPhases
    )
    func largest(phase: RecordingPhase) throws {
        try ComponentScripts.expectInside(
            RecordingBar(
                phase: phase,
                levels: Self.levels,
                onDelete: {},
                onPause: {},
                onResume: {},
                onSend: {}
            ),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }

    /// At the largest size the time and the slide hint kept to one line, and drew past both sides of a narrow phone.
    @Test("At accessibility text sizes the slide hint and the levels go under the status", arguments: [
        RecordingPhase.held(since: RecordingBarTests.now), .locked(since: RecordingBarTests.now)
    ])
    func stackedAtAccessibilitySizes(phase: RecordingPhase) throws {
        func height(_ textSize: DynamicTypeSize) throws -> Int {
            let bar = RecordingBar(phase: phase, levels: Self.levels, onDelete: {})
            return try ScriptDrawing.draw(bar, textSize: textSize, width: ComponentScripts.narrowWidth).frame.height
        }
        #expect(try height(.accessibility1) > height(.large))
    }

    @Test("On hold with the app's player, the ring and the player stay inside a narrow phone at the largest size")
    func largestWithPlayer() throws {
        try ComponentScripts.expectInside(
            RecordingBar(phase: .paused(length: .seconds(12)), onDelete: {}, onResume: {}, onSend: {}, preview: {
                Text(verbatim: "The app's player, 0:12")
                    .fixedSize(horizontal: false, vertical: true)
            }),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its padding and spacing come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = RecordingBarMetrics(RecordingBarTokens(), in: theme)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.spacing == theme.spacing.small)
        let custom = RecordingBarMetrics(RecordingBarTokens(padding: 6, spacing: 10), in: theme)
        #expect(custom.padding == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
