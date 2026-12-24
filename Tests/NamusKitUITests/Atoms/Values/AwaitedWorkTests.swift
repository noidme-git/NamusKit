import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AwaitedWorkTests {
    /// Thrown by work that failed on its own, as a network would.
    struct Offline: Error {}

    @Test("Work cancelled with its task ended however it reports it; outside a cancelled task only CancellationError")
    func wasCancelled() async {
        // A URL session's task throws URLError(.cancelled) once the task awaiting it is cancelled.
        let cancelled = Task { @MainActor in
            (
                url: AwaitedWork.wasCancelled(URLError(.cancelled)),
                other: AwaitedWork.wasCancelled(Offline()),
                cancellation: AwaitedWork.wasCancelled(CancellationError())
            )
        }
        cancelled.cancel()
        let inCancelledTask = await cancelled.value
        #expect(inCancelledTask.url)
        #expect(inCancelledTask.other, "anything thrown once the task is cancelled ends the work, not a failure")
        #expect(inCancelledTask.cancellation)
        #expect(AwaitedWork.wasCancelled(CancellationError()))
        #expect(!AwaitedWork.wasCancelled(Offline()))
        #expect(!AwaitedWork.wasCancelled(URLError(.cancelled)), "a session cancelled on its own while the view waits")
    }

    @Test("A person's action is told how it ended once, while its view is there, and then cleared")
    func toldWhileThere() async {
        let gate = LoadGate()
        let running = HeldValue<Task<Int, Never>?>(AwaitedWork.start {
            await gate.load()
            return 7
        })
        #expect(gate.started == 1, "it starts at once, in the tap's own turn")
        let drawn = DrawnOutcome(running)
        await settle()
        gate.open()
        await settle()
        drawn.draw()
        await settle()
        drawn.draw()
        #expect(drawn.told == [7])
        #expect(running.value == nil, "cleared once told, so the view can start another")
    }

    /// Two lifetimes: some views cancelled a person's action as they went, cutting the app's work short, and ran it
    /// again as they came back; others ran it to its end and said how it went over whatever screen came next.
    @Test("A person's action runs to its end after its view has gone, which tells nothing; one that comes back, then")
    func runsOnAfterTheViewGoes() async {
        let gate = LoadGate()
        let running = HeldValue<Task<Int, Never>?>(AwaitedWork.start {
            await gate.load()
            return 7
        })
        let drawn = DrawnOutcome(running)
        await settle()
        drawn.show(false)
        gate.open()
        await settle()
        #expect(gate.finished == 1, "the app's work ended")
        #expect(gate.cancelled == 0, "never cut short as the view went")
        #expect(drawn.told.isEmpty, "the view that would tell it has gone")
        #expect(running.value != nil, "kept for a view that comes back")
        drawn.show(true)
        await settle()
        drawn.draw()
        #expect(drawn.told == [7], "told once it's back")
        #expect(gate.started == 1, "never run again")
    }

    @Test("A person's action the app stops itself is no failure, and writes nothing; any other error, given back")
    func endings() async {
        var failures: [String] = []
        let went = await AwaitedWork.ending { } failed: { failures.append("\($0)") }
        let failed = await AwaitedWork.ending { throw Offline() } failed: { failures.append("\($0)") }
        let cancelled = await AwaitedWork.ending { throw CancellationError() } failed: { failures.append("\($0)") }
        #expect(went == .went)
        #expect(failed == .failed)
        #expect(cancelled == .cancelled)
        #expect(failures == ["Offline()"])
    }
}

/// A view that tells what a person's action in `running` ended with, drawn off screen and kept drawn, which a test
/// takes away and brings back as a screen does.
@MainActor
private final class DrawnOutcome {
    private let running: HeldValue<Task<Int, Never>?>
    private let endings: HeldValue<[Int]>
    private let renderer: ImageRenderer<Shown<AnyView>>

    /// Draws the view, telling `running`'s ending.
    init(_ running: HeldValue<Task<Int, Never>?>) {
        let endings = HeldValue<[Int]>([])
        self.running = running
        self.endings = endings
        renderer = ImageRenderer(content: Self.view(running, endings: endings, isShown: true))
        draw()
    }

    /// The endings told, in turn.
    var told: [Int] {
        endings.value
    }

    /// Draws the view again, as its state now stands.
    func draw() {
        _ = renderer.cgImage
    }

    /// Shows the view, or takes it away, as a screen that comes and goes does.
    func show(_ isShown: Bool) {
        renderer.content = Self.view(running, endings: endings, isShown: isShown)
        draw()
    }

    private static func view(
        _ running: HeldValue<Task<Int, Never>?>,
        endings: HeldValue<[Int]>,
        isShown: Bool
    ) -> Shown<AnyView> {
        Shown(isShown: isShown) {
            AnyView(
                Color.clear
                    .frame(width: 10, height: 10)
                    .onOutcome(of: running.binding) { endings.value.append($0) }
            )
        }
    }
}
