import SwiftUI
import Testing
@testable import NamusKitUI

struct HoldActionTests {
    /// A hold run through some events from the start: where it ended, what each step did to the progress, and how
    /// many times it acted.
    private struct Run {
        var phase = HoldPhase.idle
        var changes: [HoldPhase.ProgressChange] = []
        var acts = 0
    }

    /// The hold after `events`, from the start.
    private static func run(_ events: [HoldPhase.Event]) -> Run {
        events.reduce(into: Run()) { run, event in
            let step = run.phase.next(event)
            run.phase = step.phase
            run.changes.append(step.progress)
            run.acts += step.acts ? 1 : 0
        }
    }

    @Test("Held for its time, it fills, acts once and empties, whichever SwiftUI reports first: release or completion")
    func completes() {
        let completionFirst = Self.run([.pressed, .completed, .released])
        #expect(completionFirst.changes == [.fills, .empties, .unchanged])
        #expect(completionFirst.acts == 1)
        #expect(completionFirst.phase == .idle)
        let releaseFirst = Self.run([.pressed, .released, .completed])
        #expect(releaseFirst.acts == 1)
        #expect(releaseFirst.changes.last == .empties)
    }

    @Test("Let go early, it empties and doesn't act")
    func cancels() {
        let cancelled = Self.run([.pressed, .released])
        #expect(cancelled.changes == [.fills, .empties])
        #expect(cancelled.acts == 0)
        #expect(cancelled.phase == .idle)
    }

    @Test("A second hold fills again from the start, and acts again")
    func holdsAgain() {
        let twice = Self.run([.pressed, .completed, .released, .pressed, .completed, .released])
        #expect(twice.acts == 2)
        #expect(Self.run([.pressed, .pressed]).changes == [.fills, .unchanged])
        #expect(Self.run([.released]).acts == 0)
    }

    @Test("A duration is read in seconds, never below 0", arguments: [
        (Duration.seconds(2), 2.0), (.milliseconds(1_500), 1.5), (.zero, 0.0), (.seconds(-1), 0.0)
    ])
    func seconds(duration: Duration, seconds: Double) {
        #expect(abs(HoldLook.seconds(duration) - seconds) < 1e-9)
    }

    @Test("Assistive technologies offer the action by name, \"Confirm\" or the app's, never while disabled")
    func accessibility() {
        let element = HoldLook.element(label: nil, isEnabled: true)
        #expect(element.actions == [.init(name: HoldLook.confirm, action: .perform)])
        #expect(element.label == nil, "the view keeps its own label")
        #expect(element.traits.isEmpty)
        #expect(element.hitSide >= HitArea.minimumSize)
        let send = Text(verbatim: "Send alert")
        #expect(HoldLook.element(label: send, isEnabled: true).actions.map(\.name) == [send])
        #expect(HoldLook.element(label: send, isEnabled: false).actions.isEmpty)
        #expect(StringCatalogTests.kitWords.contains("Confirm"))
    }

    @Test("A finger may wander half a tap area and still hold")
    func steadyFinger() {
        #expect(HoldLook.maximumDistance == HitArea.minimumSize / 2)
    }
}
