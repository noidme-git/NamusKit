import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct HoldActionTests {
    /// When the finger first goes down, in every run.
    private static let start = Date(timeIntervalSinceReferenceDate: 5_000)

    /// How long every hold in a run takes, in seconds.
    private static let duration: TimeInterval = 2

    /// A release `seconds` after the start.
    private static func released(after seconds: TimeInterval = 0.5) -> HoldPhase.Event {
        .released(start.addingTimeInterval(seconds))
    }

    /// A hold run through some events from the start: where it ended, whether each step emptied the progress, how
    /// many times it acted, and what it told the control built on it.
    private struct Run {
        var phase = HoldPhase.idle
        var empties: [Bool] = []
        var acts = 0
        var reports: [HoldReport] = []
    }

    /// The hold after `events`, from the start.
    private static func run(_ events: [HoldPhase.Event]) -> Run {
        events.reduce(into: Run()) { run, event in
            let step = run.phase.next(event, duration: duration)
            run.phase = step.phase
            run.empties.append(step.empties)
            run.acts += step.acts ? 1 : 0
            run.reports += step.report.map { [$0] } ?? []
        }
    }

    @Test("Held for its time, it acts once and empties, whichever SwiftUI reports first: release or completion")
    func completes() {
        let completionFirst = Self.run([.pressed(Self.start), .completed, Self.released(after: Self.duration)])
        #expect(completionFirst.empties == [false, true, false])
        #expect(completionFirst.acts == 1)
        #expect(completionFirst.phase == .idle)
        #expect(completionFirst.reports == [.began])
        let releaseFirst = Self.run([.pressed(Self.start), Self.released(after: Self.duration), .completed])
        #expect(releaseFirst.acts == 1)
        #expect(releaseFirst.empties.last == true)
        // A release at the end of the time is the completion's, so the control hears no hold let go early.
        #expect(releaseFirst.reports == [.began])
    }

    @Test("Let go early, it empties and doesn't act, and tells the control how far it got")
    func cancels() {
        let cancelled = Self.run([.pressed(Self.start), Self.released(after: 1.5)])
        #expect(cancelled.empties == [false, true])
        #expect(cancelled.acts == 0)
        #expect(cancelled.phase == .idle)
        #expect(cancelled.reports == [.began, .letGo(progress: 0.75)])
        #expect(HoldPhase.release(after: 0, of: 2) == .letGo(progress: 0))
        #expect(HoldPhase.release(after: 2.1, of: 2) == nil)
        // A frame or more short of the time is a hold let go early.
        #expect(HoldPhase.release(after: 1.9, of: 2) == .letGo(progress: 0.95))
    }

    /// The time held runs from SwiftUI's report of the press, which can come after the touch the gesture times from,
    /// so a hold that ran its time was told as cancelled, then confirmed.
    @Test("A release a few milliseconds short of the time, before the completion, acts and tells of no hold let go")
    func releaseJustShort() {
        let run = Self.run([.pressed(Self.start), Self.released(after: Self.duration - 0.004), .completed])
        #expect(run.acts == 1)
        #expect(run.reports == [.began])
        #expect(HoldPhase.releaseTolerance > 0.004)
    }

    @Test("A second hold starts again from its own press, and acts again")
    func holdsAgain() {
        let later = Self.start.addingTimeInterval(10)
        let twice = Self.run([
            .pressed(Self.start), .completed, Self.released(after: 2), .pressed(later), .completed,
            Self.released(after: 12)
        ])
        #expect(twice.acts == 2)
        #expect(Self.run([.pressed(Self.start), .completed, .pressed(later)]).phase == .holding(since: later))
        #expect(Self.run([Self.released()]).acts == 0)
    }

    @Test("A press while holding keeps the time the finger first went down")
    func keepsItsStart() {
        let run = Self.run([.pressed(Self.start), .pressed(Self.start.addingTimeInterval(1))])
        #expect(run.phase == .holding(since: Self.start))
        #expect(run.empties == [false, false])
    }

    /// The hold set its progress to 1 the moment the finger went down, in an animation, so anything that read it,
    /// VoiceOver's reading of the ring included, heard "100 percent" for the whole hold.
    @Test("The progress is the time held on the clock: half at half the time, whole at the end, nothing before")
    func progressFollowsTheClock() throws {
        let holding = HoldPhase.idle.next(.pressed(Self.start), duration: Self.duration).phase
        let duration = 2.0
        #expect(try #require(holding.progress(at: Self.start, duration: duration)) == 0)
        let half = try #require(holding.progress(at: Self.start.addingTimeInterval(duration / 2), duration: duration))
        #expect(abs(half - 0.5) < 1e-9)
        let quarter = try #require(holding.progress(at: Self.start.addingTimeInterval(0.5), duration: duration))
        #expect(abs(quarter - 0.25) < 1e-9)
        #expect(holding.progress(at: Self.start.addingTimeInterval(duration), duration: duration) == 1)
        #expect(holding.progress(at: Self.start.addingTimeInterval(9), duration: duration) == 1)
        #expect(holding.progress(at: Self.start.addingTimeInterval(-1), duration: duration) == 0)
    }

    @Test("Only a hold under way has progress: none at rest, and none once it has acted")
    func progressOnlyWhileHolding() {
        #expect(HoldPhase.idle.progress(at: Self.start, duration: 2) == nil)
        #expect(HoldPhase.completed.progress(at: Self.start, duration: 2) == nil)
        #expect(!HoldPhase.idle.isHolding)
        #expect(!HoldPhase.completed.isHolding)
        #expect(HoldPhase.holding(since: Self.start).isHolding)
    }

    @Test("Progress runs at an even pace from 0 to 1, kept within them, and a hold of no time is whole at once",
          arguments: [(0.0, 2.0, 0.0), (0.5, 2.0, 0.25), (1.0, 2.0, 0.5), (1.5, 2.0, 0.75), (3.0, 2.0, 1.0),
                      (-1.0, 2.0, 0.0), (0.0, 0.0, 1.0)])
    func evenPace(elapsed: TimeInterval, duration: TimeInterval, expected: Double) {
        #expect(abs(HoldPhase.progress(elapsed: elapsed, duration: duration) - expected) < 1e-9)
    }

    @Test("Between ticks of the clock the progress moves linearly, within one frame of the theme's clock")
    func fillsBetweenTicks() {
        #expect(HoldLook.fillAnimation == .linear(duration: Theme.MotionStyle.frameInterval))
    }

    @Test("A duration is read in seconds, never below 0", arguments: [
        (Duration.seconds(2), 2.0), (.milliseconds(1_500), 1.5), (.zero, 0.0), (.seconds(-1), 0.0)
    ])
    func seconds(duration: Duration, seconds: Double) {
        #expect(abs(HoldLook.seconds(duration) - seconds) < 1e-9)
    }

    /// Choosing the action by name is the deliberate step that holding is for touch, so activating the view, as a
    /// double tap does, doesn't act, and choosing it runs the action at once: asking to confirm belongs to the control
    /// built on the hold, such as a hold-to-confirm button (the owner's choice, 9 Dec). Its name is the app's, which
    /// says what holding does, and a hint tells someone whose double tap did nothing where the action is. The hint
    /// said "Actions available", which VoiceOver already says of a view with actions, so it was heard twice.
    @Test("Assistive technologies offer the app's action by name, with a hint to choose it there, not a double tap")
    func accessibility() {
        let send = Text(verbatim: "Send alert")
        let accessibility = HoldLook.accessibility(label: send, isEnabled: true)
        #expect(accessibility.actions == [.init(.given(send), runs: ActionSource.accessibilityAction)])
        #expect(accessibility.hint == .kit(HoldLook.chooseFromActions))
        #expect(accessibility.englishHint == "Choose it from the actions; a double tap does nothing")
        #expect(accessibility.englishHint != "Actions available", "VoiceOver says that itself")
        #expect(accessibility.activation == nil, "a double tap doesn't act")
        #expect(accessibility.label == .own, "the view keeps its own label")
        #expect(accessibility.element == .asDrawn)
        #expect(accessibility.traits.isEmpty)
        #expect((accessibility.minimumHitSide ?? 0) >= HitArea.minimumSize)
        #expect(StringCatalogTests.kitWords.contains("Choose it from the actions; a double tap does nothing"))
    }

    @Test("Disabled, the hold offers no action, and no hint of one")
    func disabledAccessibility() {
        let accessibility = HoldLook.accessibility(label: Text(verbatim: "Send alert"), isEnabled: false)
        #expect(accessibility.actions.isEmpty)
        #expect(accessibility.hint == nil)
    }

    @Test("A finger may wander half a tap area and still hold")
    func steadyFinger() {
        #expect(HoldLook.maximumDistance == HitArea.minimumSize / 2)
    }
}
