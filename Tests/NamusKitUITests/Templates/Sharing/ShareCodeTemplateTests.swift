import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The share-code template: what a share, a scan and a reset write, how a confirmed reset runs and fails, what it
/// draws, its share and scan buttons in the secondary style, a reset only with the app's words and reset, and its
/// layout in both directions and at the largest text size.
@MainActor
struct ShareCodeTemplateTests {
    typealias Written = LogCoverageTests.Written

    @Test("The events write each share, scan and confirmed reset at info, and a failed reset at error")
    func entries() {
        let log = ComponentLog()
        let events = ShareCodeTemplateEvents(log: log.log)
        events.shareTapped()
        events.scanTapped()
        events.resetConfirmed()
        events.resetFailed(ShareCodeTestFailure.offline)
        #expect(log.written == [
            Written(.info, "shareTapped"),
            Written(.info, "scanTapped"),
            Written(.info, "resetConfirmed"),
            Written(.error, "resetFailed error=ShareCodeTestFailure.offline")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == ShareCodeTemplateEvents.category })
    }

    @Test("A tap on share or scan writes which, before the app's own action runs")
    func tapsAreWritten() {
        let log = ComponentLog()
        let events = ShareCodeTemplateEvents(log: log.log)
        var heard: [[Written]] = []
        ShareCodeTemplateLook.run(.share, events: events) { heard.append(log.written) }
        ShareCodeTemplateLook.run(.scan, events: events) { heard.append(log.written) }
        #expect(heard == [
            [Written(.info, "shareTapped")],
            [Written(.info, "shareTapped"), Written(.info, "scanTapped")]
        ])
    }

    @Test("A confirmed reset is written, then runs the app's reset in a task of its own; the button waits for its end")
    func resetRuns() async {
        let log = ComponentLog()
        let events = ShareCodeTemplateEvents(log: log.log)
        let isResetting = HeldValue(false)
        let heard = HeldValue<[Written]>([])
        let gate = LoadGate()
        let task = ShareCodeTemplateLook.reset(isResetting.binding, events: events) {
            heard.value = log.written
            await gate.load()
        }
        // Started before the test waits for anything.
        #expect(gate.started == 1)
        #expect(heard.value == [Written(.info, "resetConfirmed")])
        #expect(isResetting.value)
        #expect(ShareCodeTemplateLook.reset(isResetting.binding, events: events) {} == nil, "one reset at a time")
        gate.open()
        await task?.value
        #expect(gate.finished == 1)
        #expect(gate.cancelled == 0)
        #expect(!isResetting.value)
        #expect(log.written == [Written(.info, "resetConfirmed")])
    }

    @Test("A reset that throws is written at error, with the error's type and case; a cancelled one writes nothing")
    func resetFails() async {
        let log = ComponentLog()
        let events = ShareCodeTemplateEvents(log: log.log)
        let isResetting = HeldValue(false)
        await ShareCodeTemplateLook.reset(isResetting.binding, events: events) {
            throw ShareCodeTestFailure.offline
        }?.value
        #expect(!isResetting.value)
        await ShareCodeTemplateLook.reset(isResetting.binding, events: events) {
            throw CancellationError()
        }?.value
        #expect(!isResetting.value)
        #expect(log.written == [
            Written(.info, "resetConfirmed"),
            Written(.error, "resetFailed error=ShareCodeTestFailure.offline"),
            Written(.info, "resetConfirmed")
        ])
    }

    @Test("Drawn under a log, it writes that it shows and goes, never the app's words")
    func drawn() {
        let log = ComponentLog()
        func shareCode(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                ShareCodeTemplate(
                    resetTitle: Text(verbatim: LogCoverageTests.appText),
                    resetMessage: Text(verbatim: LogCoverageTests.appText)
                ) {
                    Text(verbatim: LogCoverageTests.appText)
                } header: {
                    Text(verbatim: LogCoverageTests.appText)
                } link: {
                    Text(verbatim: LogCoverageTests.appText)
                } reset: {}
                .frame(width: 390, height: 640)
            }
            .log(log.log)
        }
        let stage = Stage(shareCode(isShown: true))
        stage.show(shareCode(isShown: false))
        let written = log.sink.entries.filter { $0.category == ShareCodeTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("It draws the app's code and its link")
    func drawsCodeAndLink() throws {
        let shareCode = ShareCodeTemplate {
            ComponentDirection.probe(ComponentDirection.red)
        } link: {
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .frame(width: 390, height: 640)
        let code = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: shareCode,
            family: .solid,
            direction: .leftToRight
        )
        let link = try ComponentDirection.centre(
            of: ComponentDirection.blue,
            in: shareCode,
            family: .solid,
            direction: .leftToRight
        )
        #expect(code != nil)
        #expect(link != nil)
    }

    @Test("It draws a reset button in the app's words where the app gives a reset, and none where it doesn't")
    func drawsReset() throws {
        func shareCode(canReset: Bool) -> some View {
            ShareCodeTemplate(
                resetTitle: ComponentDirection.probe(ComponentDirection.red),
                code: { Text(verbatim: "Code") },
                reset: canReset ? { @MainActor in } : nil
            )
            .frame(width: 390, height: 640)
        }
        let offered = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: shareCode(canReset: true),
            family: .solid,
            direction: .leftToRight
        )
        let withheld = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: shareCode(canReset: false),
            family: .solid,
            direction: .leftToRight
        )
        #expect(offered != nil)
        #expect(withheld == nil)
    }

    @Test(
        "A plain button in the share or scan slot is drawn in the secondary style, on the accent's quiet surface",
        arguments: [ShareCodeTemplateLook.Action.share, .scan]
    )
    func actionsDrawnSecondary(action: ShareCodeTemplateLook.Action) throws {
        func shareCode(hasButton: Bool) -> some View {
            ShareCodeTemplate {
                Text(verbatim: "Code")
            } share: {
                if hasButton, action == .share {
                    Button(String("Share Link")) {}
                }
            } scan: {
                if hasButton, action == .scan {
                    Button(String("Scan a Code")) {}
                }
            }
            .frame(width: 390, height: 640)
        }
        let palette = Theme.Family.solid.theme.palette(for: .light)
        let quiet = try #require(ButtonColors.colors(.tinted, tone: .accent, isEnabled: true, in: palette).fill)
        func surface(hasButton: Bool) throws -> Double? {
            try ComponentDirection.centre(
                of: quiet,
                in: shareCode(hasButton: hasButton),
                family: .solid,
                direction: .leftToRight
            )
        }
        #expect(try surface(hasButton: false) == nil, "nothing else on the screen is drawn on it")
        #expect(try surface(hasButton: true) != nil)
    }

    @Test(
        "Share comes before scan: on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func shareLeads(direction: LayoutDirection) throws {
        let shareCode = ShareCodeTemplate {
            Text(verbatim: "Code")
        } share: {
            Button {} label: {
                ComponentDirection.probe(ComponentDirection.red)
            }
        } scan: {
            Button {} label: {
                ComponentDirection.probe(ComponentDirection.blue)
            }
        }
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: shareCode,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size its parts scroll inside the screen")
    func largestText() throws {
        let shareCode = ShareCodeTemplate(resetTitle: Text(verbatim: "Reset Link")) {
            Text(verbatim: "Code")
        } header: {
            Text(verbatim: "Asha Rao")
        } link: {
            Text(verbatim: "https://example.com/add/asha")
        } share: {
            Button(String("Share Link")) {}
        } scan: {
            Button(String("Scan a Code")) {}
        } reset: {}
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(shareCode, width: 390, height: 640, family: .solid, direction: .leftToRight)
    }
}

/// Why a test's reset failed.
enum ShareCodeTestFailure: Error {
    case offline
}
