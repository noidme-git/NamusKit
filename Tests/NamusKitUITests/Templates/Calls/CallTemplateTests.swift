import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The call template: its phases, when its chrome hides and for how long it waits, what VoiceOver reads of hidden
/// chrome and how it comes back, the notices that stay, the call made small and its name, what it writes as the call
/// moves on and is made small, and its layout in both directions and landscape.
///
/// A tap can't be made off screen: the drawn tests activate the stage's "Show controls" as Voice Control does, and
/// what a tap and a touch do is checked through the chrome's rules, the value the template keeps. The tap itself is
/// left to a device. The drawn tests on a clock wait for the template's own wait to start on it, with no time limit:
/// in a whole-suite run, a test on the main actor can wait minutes for its turn.
@MainActor
struct CallTemplateTests {
    @Test("A call's phases, in the order a call goes through them")
    func phases() {
        #expect(CallPhase.allCases == [.incoming, .outgoing, .connecting, .connected, .reconnecting, .onHold, .ended])
    }

    @Test("The chrome hides only on a connected call the app times, and never while VoiceOver or Switch Control runs")
    func chromeHides() {
        #expect(CallTemplateLook.chromeHides(phase: .connected, after: .seconds(5), isAssistiveTechnologyOn: false))
        #expect(!CallTemplateLook.chromeHides(phase: .connected, after: nil, isAssistiveTechnologyOn: false))
        #expect(!CallTemplateLook.chromeHides(phase: .connected, after: .seconds(5), isAssistiveTechnologyOn: true))
        for phase in CallPhase.allCases where phase != .connected {
            #expect(
                !CallTemplateLook.chromeHides(phase: phase, after: .seconds(5), isAssistiveTechnologyOn: false),
                "\(phase)"
            )
        }
    }

    @Test("The chrome waits the app's idle time on the clock it's given before it hides")
    func idleWaits() async {
        let clock = ImmediateClock()
        #expect(await CallTemplateLook.idle(for: .seconds(6), stopwatch: Stopwatch(clock)))
        #expect(clock.sleeps == [.seconds(6)])
    }

    @Test("A wait cut short, as by a touch or the call's end, hides nothing")
    func idleCancelled() async {
        let wait = Task { @MainActor in
            await CallTemplateLook.idle(for: .seconds(6), stopwatch: Stopwatch(ManualClock()))
        }
        wait.cancel()
        #expect(await wait.value == false)
    }

    @Test("Hidden chrome is skipped by VoiceOver; shown, each part of it is a group read in order")
    func chromeReading() {
        #expect(TemplateStageLook.chrome(isShown: false).isHidden)
        #expect(!TemplateStageLook.chrome(isShown: true).isHidden)
        #expect(TemplateStageLook.chrome(isShown: true).element == .container)
    }

    @Test("Show controls is one button, there only while the chrome is hidden, and Voice Control answers to its name")
    func showControlsReading() {
        let hidden = TemplateStageLook.showChrome(isChromeShown: false)
        #expect(!hidden.isHidden)
        #expect(hidden.traits.contains(.isButton))
        #expect(hidden.element == .ignoringParts)
        #expect(AccessibilityWords(hidden).label == "Show controls")
        #expect(TemplateStageLook.showChrome(isChromeShown: true).isHidden)
    }

    @Test("On video the header and the controls fade away, while the notices about the call stay")
    func noticesStay() async throws {
        let clock = ManualClock()
        let drawn = DrawnAccessibility(
            CallTemplate(phase: .connected, chromeHidesAfter: .seconds(5)) {
                TemplateDrawing.bar(ComponentDirection.blue)
            } header: {
                TemplateDrawing.bar(ComponentDirection.red)
            } notices: {
                TemplateDrawing.bar(InfoTemplateTests.green)
            }
            .frame(width: 390, height: 844)
            .environment(\.viewClock, ViewClock(clock))
            .environment(\.colorScheme, .light)
            .environment(\._accessibilityReduceTransparency, true),
            theme: Theme.Family.solid.theme
        )
        let shown = try #require(drawn.draw().flatMap(Pixels.init))
        #expect(shown.rowSpan(showing: ComponentDirection.red) != nil)
        #expect(shown.rowSpan(showing: InfoTemplateTests.green) != nil)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await settle()
        let hidden = try #require(drawn.draw().flatMap(Pixels.init))
        #expect(hidden.rowSpan(showing: ComponentDirection.red) == nil, "the header fades")
        #expect(hidden.rowSpan(showing: ComponentDirection.blue) == nil, "the controls fade")
        #expect(
            hidden.rowSpan(showing: InfoTemplateTests.green) == shown.rowSpan(showing: InfoTemplateTests.green),
            "the notices stay where they were"
        )
    }

    @Test("The events write the phase, and the call made small and restored, at notice")
    func entries() {
        let log = ComponentLog()
        let events = CallTemplateEvents(log: log.log)
        events.callPhase(.reconnecting)
        events.minimized()
        events.restored()
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "callPhase phase=reconnecting"),
            LogCoverageTests.Written(.notice, "minimized"),
            LogCoverageTests.Written(.notice, "restored")
        ])
        #expect(log.sink.entries.map(\.category) == Array(repeating: CallTemplateEvents.category, count: 3))
    }

    @Test("Drawn under a log, it writes each phase the call goes through, never the app's words")
    func drawnPhases() {
        let log = ComponentLog()
        func call(_ phase: CallPhase) -> some View {
            CallTemplate(phase: phase) {
                Text(verbatim: LogCoverageTests.appText)
            } header: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 844)
            .log(log.log)
        }
        let stage = Stage(call(.outgoing))
        stage.show(call(.connecting))
        stage.show(call(.connected))
        let written = log.sink.entries.filter { $0.category == CallTemplateEvents.category }
        // The first phase is written as the call is first drawn, before the frame writes that it appeared.
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "callPhase phase=outgoing"),
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.notice, "callPhase phase=connecting"),
            LogCoverageTests.Written(.notice, "callPhase phase=connected")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("Made small it draws only the app's tile, and writes so; made full again, it writes that it's restored")
    func drawnMinimized() {
        let log = ComponentLog()
        func call(isMinimized: Bool) -> some View {
            CallTemplate(phase: .connected, isMinimized: .constant(isMinimized)) {
                Text(verbatim: LogCoverageTests.appText)
            } minimizedTile: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 844)
            .log(log.log)
        }
        let stage = Stage(call(isMinimized: false))
        stage.show(call(isMinimized: true))
        stage.show(call(isMinimized: false))
        let messages = log.sink.entries.filter { $0.category == CallTemplateEvents.category }.map(\.message)
        #expect(messages.filter { ["minimized", "restored"].contains($0) } == ["minimized", "restored"])
        #expect(messages.filter { $0 == "appeared phase=loaded" }.count == 2, "the full call shows twice")
        #expect(messages.contains("disappeared"), "and goes while it's small")
    }

    @Test("Made small, VoiceOver reads only the app's tile, not the call's screen")
    func minimizedReading() {
        func applied(isMinimized: Bool) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(
                in: CallTemplate(phase: .connected, isMinimized: .constant(isMinimized)) {
                    Text(verbatim: "Mute")
                } minimizedTile: {
                    Text(verbatim: "Asha Rao, 3:12")
                }
                .frame(width: 390, height: 844)
            )
        }
        #expect(applied(isMinimized: false).contains(TemplateFrameLook.frame))
        #expect(!applied(isMinimized: true).contains(TemplateFrameLook.frame))
    }

    @Test("Made small, a tile of video alone is still named: Return to call, then any words the app put in it")
    func minimizedTileNamed() throws {
        let applied = AppliedAccessibilityReading.values(
            in: CallTemplate(phase: .connected, isMinimized: .constant(true)) {
                Text(verbatim: "Mute")
            } minimizedTile: {
                Color.gray
                    .frame(width: 96, height: 128)
            }
            .frame(width: 390, height: 844)
        )
        let tile = try #require(applied.first { AccessibilityStructure($0).label == .wordsThenOwn })
        #expect(AccessibilityWords(tile).label == "Return to call")
        #expect(AccessibilityWords(tile).inputLabels == ["Return to call"], "Voice Control answers to it")
        #expect(!tile.isHidden)
    }

    @Test("Made small with a tile the app leaves out through an `if` that's false, nothing is read or takes a tap")
    func minimizedTileLeftOutByContent() {
        let showsTile = false
        let applied = AppliedAccessibilityReading.values(
            in: CallTemplate(phase: .connected, isMinimized: .constant(true)) {
                Text(verbatim: "Mute")
            } minimizedTile: {
                if showsTile {
                    Text(verbatim: "Asha Rao, 3:12")
                }
            }
            .frame(width: 390, height: 844)
        )
        #expect(!applied.contains(CallTemplateLook.minimizedTile), "no Return to call with nothing in it")
    }

    @Test("A background the app leaves out through an `if` that's false is no media: no scrim under the chrome")
    func backgroundLeftOutByContent() throws {
        let showsVideo = false
        func call(@ViewBuilder background: () -> some View) throws -> Pixels {
            let call = CallTemplate(phase: .connected) {
                Text(verbatim: "Mute")
            } background: {
                background()
            } header: {
                Text(verbatim: "Asha Rao")
            }
            .frame(width: 390, height: 844)
            return try ComponentDirection.draw(call, in: .solid, direction: .leftToRight)
        }
        let leftOut = try call {
            if showsVideo {
                Color(ComponentDirection.red)
            }
        }
        #expect(leftOut.matches(try call { EmptyView() }), "drawn as a call with no background")
    }

    @Test("The call's words of its own are keyed to the call and its stage")
    func words() {
        #expect(CallTemplateLook.returnToCallWords.key == "call-template.return-to-call")
        #expect(TemplateStageLook.showControlsWords.key == "template-stage.show-controls")
    }

    @Test(
        "Your own camera rests at the top trailing corner: the right, or the left right to left",
        arguments: ComponentDirection.directions
    )
    func cornerTrails(direction: LayoutDirection) throws {
        let call = CallTemplate(phase: .connected) {
            EmptyView()
        } corner: {
            ComponentDirection.probe(ComponentDirection.red)
        }
        .frame(width: 390, height: 844)
        let centre = try #require(
            try ComponentDirection.centre(of: ComponentDirection.red, in: call, family: .solid, direction: direction)
        )
        #expect(direction == .leftToRight ? centre > 0.5 : centre < 0.5, "\(direction): \(centre)")
    }

    @Test("In landscape its header, stage, controls and corner draw inside the screen")
    func landscape() throws {
        let call = CallTemplate(phase: .connected, chromeHidesAfter: .seconds(5)) {
            HStack {
                Text(verbatim: "Mute")
                Text(verbatim: "Camera")
                Text(verbatim: "End")
            }
        } header: {
            Text(verbatim: "Asha Rao · 3:12")
        } stage: {
            Text(verbatim: "Video")
        } notices: {
            Text(verbatim: "Poor connection")
        } corner: {
            Text(verbatim: "You")
        }
        try ComponentDirection.expectDraws(call, width: 844, height: 390, family: .solid, direction: .leftToRight)
    }
}
